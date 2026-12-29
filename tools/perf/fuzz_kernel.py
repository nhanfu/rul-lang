#!/usr/bin/env python3
"""Differential test of two Rux x86_64 toolchains on random columnar Funcs (kernels over RegionColumn).

usage: fuzz_kernel.py OLD_BUILD_DIR NEW_BUILD_DIR [first_seed [count]] [--post]

A program fills three f64 arenas and a mask arena, calls one kernel, and writes the bytes of the f64
arenas (the columns, then the kernel's results) on standard output. It is assembled and compiled with
the x64 of each directory, without the verifier, so that the write of an f64 arena as bytes is taken.
The bits, standard error and the exit code must be the same.

--post adds scalar arithmetic on reduction results and stores of mask columns. A compiler from before
colkern.rux computes both wrongly, so use it only between two compilers that have the fix.
"""
import os, random, struct, subprocess, sys, tempfile
from concurrent.futures import ProcessPoolExecutor

SPECIAL = [0.0, -0.0, 1.0, -1.0, float("inf"), float("-inf"), float("nan"), -float("nan"), 5e-324,
           1.7976931348623157e308, -1.7976931348623157e308, 3.5]
CAP = 512  # elements of an f64 arena: the columns use at most CAP / 8, so that the arena can be written as bytes


class Gen:
    def __init__(self, seed, post):
        self.r = random.Random(seed)
        self.post = post

    def value(self):
        r = self.r
        if r.random() < self.special:
            return r.choice(SPECIAL)
        return r.uniform(-100.0, 100.0) if r.random() < 0.7 else float(r.randrange(-3, 4))

    def lit(self, v):
        if v != v:
            return "nan"
        if v == float("inf"):
            return "1e999"
        if v == float("-inf"):
            return "-1e999"
        return repr(v)

    def program(self):
        r = self.r
        self.special = r.choice([0.0, 0.05, 0.4])
        size = r.choice([r.randrange(0, 12), r.randrange(8, 40), r.randrange(30, CAP // 8 + 1)])
        fill = max(size, 1)
        body, names = [], []

        def node(text):
            name = "$k%d" % len(names)
            names.append(name)
            body.append("%s = %s" % (name, text))
            return name

        cols, masks, scalars = [], [], []
        n = node("Add %0 0")

        def column():
            return node("RegionColumn f64x8 fg=1 pol=simd proof=0 tok=pure a=%d b=%s" % (r.randrange(3), n))

        def mask():
            return node("RegionColumn maskx8 fg=1 pol=simd proof=0 tok=pure a=3 b=%s" % n)

        for _ in range(r.randrange(0, 3)):
            v = r.choice(SPECIAL) if r.random() < 0.3 else r.uniform(-5.0, 5.0)
            scalars.append(node("ConstF64 %s" % self.lit(v if v == v else 0.25)))
        if r.random() < 0.2:
            scalars.append(node("LocalGet f64x1 1"))
        cols.append(column())
        reds, stores = 0, 0

        def arg():
            if scalars and r.random() < 0.2:
                return r.choice(scalars)
            if r.random() < 0.4:
                return cols[-1 - r.randrange(min(3, len(cols)))]
            return r.choice(cols)

        for _ in range(r.randrange(1, r.choice([5, 12, 40, 40, 150]))):
            k = r.randrange(10)
            if k < 4:
                a, b = r.choice(cols), arg()
                if r.random() < 0.5:
                    a, b = b, a
                cols.append(node("%s f64x8 fg=1 pol=simd a=%s b=%s" % (r.choice(["Add", "Sub", "Mul", "Div"]), a, b)))
            elif k == 4:
                cols.append(column())
            elif k == 5:
                masks.append(mask())
            elif k == 6 and masks:
                cols.append(node("SelectZero f64x8 fg=1 pol=simd a=%s b=%s" % (r.choice(masks), arg())))
            elif k == 7:
                stores += 1
                if self.post and masks and r.random() < 0.3:
                    node("RegionColumnStore maskx8 fg=1 pol=simd proof=0 tok=pure a=3 b=%s c=%s" % (n, r.choice(masks)))
                else:
                    node("RegionColumnStore f64x8 fg=1 pol=simd proof=0 tok=pure a=%d b=%s c=%s"
                         % (r.randrange(3), n, r.choice(cols)))
            elif k >= 8 and reds < r.choice([1, 2, 4, 6, 8]):
                reds += 1
                op = r.choice(["ReduceSum", "ReduceSum", "ReduceMax", "ReduceMin"])
                source = arg() if r.random() < 0.9 else r.choice(cols)
                node("%s f64x1 fg=1 pol=simd a=%s b=0" % (op, source))
        results = [t.split(" = ")[0] for t in body if " = Reduce" in t]
        if not results:
            results = [node("ReduceSum f64x1 fg=1 pol=simd a=%s b=0" % r.choice(cols))]
        if self.post and r.random() < 0.6:
            out = results[0]
            for x in results[1:] + [r.choice(scalars + results)]:
                out = node("%s f64x1 fg=1 pol=simd a=%s b=%s" % (r.choice(["Add", "Sub", "Mul"]), out, x))
            results.append(out)

        head = ["cap STDIO"]
        for k, kind in enumerate(["f64", "f64", "f64", "mask", "f64"]):
            head.append("proof %d rule=region_decl target=%d lo=0 hi=%d witness=%s:plain" % (k + 1, k, CAP, kind))
        head += ["export func k 0", "proof auto rule=func_sig target=k lo=1 hi=i64 witness=f64",
                 "func_region_effect func=k slots=0,1,2,3,4 pre=owned post=owned", "export func main 1",
                 "proof auto rule=func_sig target=main lo=0 hi=0 witness=i64",
                 "func_region_effect func=main slots=0,1,2,3,4 pre=owned post=owned"]
        lines = ["Func f64x1 k"] + body
        for i, x in enumerate(results):
            lines.append("RegionStore f64x1 4 %d %s" % (i, x))
        lines += ["$ret = ConstF64 0.0", "End f64x1 $ret", "", "$entry = Func main"]
        for slot, kind in enumerate(["f64x1", "f64x1", "f64x1", "maskx1", "f64x1"]):
            lines.append("RegionNew %s %d %d" % (kind, slot, CAP))
        tmp = 0
        for slot in range(3):
            for i in range(fill):
                tmp += 1
                lines.append("$f%d = ConstF64 %s" % (tmp, self.lit(self.value())))
                lines.append("RegionStore f64x1 %d %d $f%d" % (slot, i, tmp))
        for i in range(fill):
            tmp += 1
            lines.append("$f%d = CmpEq 1 %d" % (tmp, r.randrange(2)))
            lines.append("RegionStore maskx1 3 %d $f%d" % (i, tmp))
        lines.append("_ = Call f64x1 k(%d)" % size)
        for slot in (0, 1, 2, 4):
            lines.append("_ = SysWrite 1 %d 0 %d" % (slot, CAP))
        lines.append("_ = SysWrite 1 3 0 %d" % fill)
        lines += ["_ = SysExit 0", "End 0", "", "output $entry"]
        return "\n".join(head + lines) + "\n"


def tool(build, name, data):
    return subprocess.run([os.path.join(build, name)], input=data, capture_output=True, timeout=60)


def one(old, new, seed, post):
    text = Gen(seed, post).program()
    p = tool(new, "asm", text.encode())
    if p.returncode:
        return "reject", "asm: %s" % p.stderr.decode(errors="replace")[:300]
    x = p.stdout
    with tempfile.TemporaryDirectory() as d:
        got = []
        for tag, build in (("old", old), ("new", new)):
            q = tool(build, "x64", x)
            if q.returncode:
                got.append(("compile", q.returncode, q.stderr))
                continue
            exe = os.path.join(d, tag)
            with open(exe, "wb") as f:
                f.write(q.stdout)
            os.chmod(exe, 0o755)
            e = subprocess.run([exe], cwd=d, capture_output=True, timeout=60)
            got.append((e.returncode, e.stdout, e.stderr))
    if got[0] != got[1]:
        with open("fuzz-kernel-%d.rul" % seed, "w") as f:
            f.write(text)
        return "DIFF", "%r %r" % (got[0][:1], got[1][:1])
    if got[0][0] == "compile":
        return "reject", "x64: %s" % got[0][2].decode(errors="replace")[:300]
    return "same", "exit %s, %d bytes" % (got[0][0], len(got[0][1]))


def main():
    post = "--post" in sys.argv
    args = [a for a in sys.argv[1:] if a != "--post"]
    old, new = (os.path.abspath(p) for p in args[:2])
    first = int(args[2]) if len(args) > 2 else 0
    count = int(args[3]) if len(args) > 3 else 2000
    seeds = range(first, first + count)
    tally, shown = {}, 0
    with ProcessPoolExecutor(os.cpu_count()) as pool:
        results = pool.map(one, [old] * count, [new] * count, seeds, [post] * count, chunksize=10)
        for seed, (kind, note) in zip(seeds, results):
            tally[kind] = tally.get(kind, 0) + 1
            if kind == "same":
                tally[note.split(",")[0]] = tally.get(note.split(",")[0], 0) + 1
            elif shown < 6:
                shown += 1
                print(kind, seed, note)
    print(tally)
    sys.exit(1 if tally.get("DIFF") else 0)


if __name__ == "__main__":
    main()
