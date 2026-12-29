#!/usr/bin/env python3
"""Differential test of two Rux x86_64 toolchains on random columnar (arena) programs.

usage: fuzz_col.py OLD_BUILD_DIR NEW_BUILD_DIR [first_seed [count]]

Each program is assembled and verified once with OLD_BUILD_DIR, turned into an executable by the x64 of
both directories and run on the same arena file. Standard output (the result bits), standard error and
the exit code must be the same, so traps and contract failures must match too. The values include NaN,
infinities, signed zeros and denormals. A failing program is kept as fuzz-SEED.rul and fuzz-SEED.bin in
the current directory.
"""
import os, random, struct, subprocess, sys, tempfile
from concurrent.futures import ProcessPoolExecutor

SPECIAL = [0.0, -0.0, 1.0, -1.0, float("inf"), float("-inf"), float("nan"), -float("nan"), 5e-324, -5e-324,
           2.2250738585072014e-308, 1.7976931348623157e308, -1.7976931348623157e308, 709.8, -745.2, 1e300, 3.5]


class Gen:
    def __init__(self, seed):
        self.r = random.Random(seed)
        r = self.r
        self.n = r.choice([r.randrange(1, 40), r.randrange(4, 40), r.randrange(30, 700)])
        # windows: every column of the loop has this length
        self.m = self.n if r.random() < 0.7 else r.randrange(1, self.n + 1)
        self.nodes, self.proofs = [], []
        self.special = r.choice([0.0, 0.0, 0.02, 0.3])

    def value(self):
        r = self.r
        if r.random() < self.special:
            return r.choice(SPECIAL)
        k = r.random()
        if k < 0.5:
            return r.uniform(-10.0, 10.0)
        if k < 0.8:
            return float(r.randrange(-3, 4))
        return r.uniform(-1e6, 1e6)

    def node(self, op, lane, rest):
        name = "v%d" % len(self.nodes)
        self.nodes.append("node $%s = %s %s fg=1 pol=simd %s" % (name, op, lane, rest))
        return name

    def proof(self, text):
        self.proofs.append("proof %d %s" % (len(self.proofs) + 1, text))
        return len(self.proofs)

    def index_values(self):
        r = self.r
        bad = r.random() < 0.25
        out = []
        for _ in range(self.n):
            v = float(r.randrange(self.m))
            if bad and r.random() < 0.03:
                v = r.choice([-1.0, float(self.m), float(self.n + 5), 0.5, float("nan"), float("inf"), 1e300,
                              4294967296.0, -4294967296.0, 2147483648.0, -0.0])
            out.append(v)
        return out

    def program(self):
        r = self.r
        n, m = self.n, self.m
        data = [self.value() for _ in range(2 * n)] + self.index_values()
        mode = r.choice(["plain", "plain", "plain", "filter", "gather", "both"])
        trans = r.random() < (0.25 if mode == "plain" else 0.05)
        cols, masks, consts = [], [], []

        def column(k):
            v = self.node("ArenaInput", "f64x8", "tok=read(%d,1) a=%d b=0" % (k, k))
            if m == n and r.random() < 0.8:
                return v
            lo = r.randrange(0, n - m + 1)
            p = self.proof("rule=slice_bounds target=%d lo=%d hi=%d witness=0" % (k, lo, lo + m))
            return self.node("ArenaSlice", "f64x8", "proof=%d a=$%s b=0" % (p, v))

        for k in (0, 1):
            cols.append(column(k))
        index = column(2)
        for _ in range(r.randrange(0, 3)):
            v = r.choice(SPECIAL) if r.random() < 0.3 else r.uniform(-5.0, 5.0)
            if v != v:
                v = 0.25
            text = "1e999" if v == float("inf") else "-1e999" if v == float("-inf") else repr(v)
            consts.append(self.node("ConstF64", "f64x1", "const=%s" % text))

        def arg():
            if consts and r.random() < 0.15:
                return r.choice(consts)
            if r.random() < 0.4:
                return cols[-1 - r.randrange(min(3, len(cols)))]
            return r.choice(cols)

        unary = ["Abs", "Sqrt", "Floor", "Ceil"] + (["Ln", "Exp"] if trans else [])
        for _ in range(r.randrange(1, r.choice([6, 14, 45, 45, 150]))):
            k = r.randrange(12)
            if k < 3:
                op = r.choice(["Add", "Sub", "Mul", "Div", "Min", "Max"])
                a, b = r.choice(cols), arg()
                if r.random() < 0.5:
                    a, b = b, a
                cols.append(self.node(op, "f64x8", "a=$%s b=$%s" % (a, b)))
            elif k == 3:
                cols.append(self.node(r.choice(unary), "f64x8", "a=$%s b=0" % r.choice(cols)))
            elif k == 4:
                cols.append(self.node("Fma", "f64x8", "a=$%s b=$%s c=$%s" % (r.choice(cols), arg(), arg())))
            elif k in (5, 6):
                op = r.choice(["CmpGt", "CmpLt", "CmpEq"])
                a, b = r.choice(cols), arg()
                if r.random() < 0.5:
                    a, b = b, a
                masks.append(self.node(op, "maskx8", "a=$%s b=$%s" % (a, b)))
            elif k == 7 and masks:
                masks.append(self.node(r.choice(["MaskAnd", "MaskOr"]), "maskx8",
                                       "a=$%s b=$%s" % (r.choice(masks), r.choice(masks))))
            elif k == 8 and masks:
                cols.append(self.node("SelectZero", "f64x8", "a=$%s b=$%s" % (r.choice(masks), arg())))
            elif k == 10 and mode in ("gather", "both"):
                hi = m if r.random() < 0.9 else r.randrange(1, m + 1)
                at = next(i for i, t in enumerate(self.nodes) if t.startswith("node $%s " % index))
                p = self.proof("rule=gather_bounds target=0 lo=0 hi=%d witness=%d" % (hi, at))
                cols.append(self.node("Gather", "f64x8", "proof=%d a=$%s b=$%s" % (p, cols[0], index)))
            elif k == 11:
                cols.append(column(r.randrange(2)))
        # keep many values alive to the end
        if r.random() < 0.3 and len(cols) > 4:
            acc = cols[-1]
            for c in r.sample(cols, min(len(cols), r.randrange(3, 30))):
                acc = self.node(r.choice(["Add", "Sub", "Max"]), "f64x8", "a=$%s b=$%s" % (acc, c))
            cols.append(acc)

        # the verifier takes a compacted column only alone: it goes to the one reduction
        filtered = mode in ("filter", "both")
        if filtered:
            if not masks or r.random() < 0.2:
                masks.append(self.node("CmpGt", "maskx8", "a=$%s b=$%s" % (r.choice(cols), arg())))
            last = self.node("FilterCompact", "f64x8", "a=$%s b=$%s" % (r.choice(masks), cols[-1]))
            for _ in range(r.choice([0, 0, 1, 2])):
                last = self.node(r.choice(unary), "f64x8", "a=$%s b=0" % last)
        single = filtered or any(" = Gather " in t for t in self.nodes)

        reds = []
        for _ in range(1 if single else r.choice([1, 1, 2, 3, 5, 9])):
            op = r.choice(["ReduceSum", "ReduceSum", "ReduceMax", "ReduceMin"])
            source = cols[-1] if r.random() < 0.6 else r.choice(cols)
            if filtered:
                source = last
            reds.append(self.node(op, "f64x1", "a=$%s b=0" % source))
        out = reds[0]
        for x in reds[1:]:
            out = self.node(r.choice(["Add", "Sub", "Mul", "Max"]), "f64x1", "a=$%s b=$%s" % (out, x))
        cap = "0x0"
        if r.random() < 0.1:
            out = self.node("AssertContract", "f64x1", "a=$%s b=0" % out)
        if r.random() < 0.05:
            cap = "NET_RING"
            out = self.node("RingEnqueue", "f64x1", "a=$%s b=0" % out)
        head = ["cap %s" % cap] + ["arena %d len=%d lane=f64x8" % (k, n) for k in range(3)]
        text = "\n".join(head + self.proofs + self.nodes + ["output $%s" % out]) + "\n"
        return text, struct.pack("<%dd" % len(data), *data)


def tool(build, name, data):
    return subprocess.run([os.path.join(build, name)], input=data, capture_output=True, timeout=60)


def one(old, new, seed):
    text, data = Gen(seed).program()
    x = text.encode()
    for name in ("asm", "vfy"):
        p = tool(old, name, x)
        if p.returncode:
            return "reject", "%s: %s" % (name, p.stderr.decode(errors="replace")[:200])
        x = p.stdout
    with tempfile.TemporaryDirectory() as d:
        with open(os.path.join(d, "data.bin"), "wb") as f:
            f.write(data)
        got = []
        for tag, build in (("old", old), ("new", new)):
            p = tool(build, "x64", x)
            if p.returncode:
                got.append(("compile", p.returncode, p.stderr))
                continue
            exe = os.path.join(d, tag)
            with open(exe, "wb") as f:
                f.write(p.stdout)
            os.chmod(exe, 0o755)
            q = subprocess.run([exe, "data.bin"], cwd=d, capture_output=True, timeout=60)
            got.append((q.returncode, q.stdout, q.stderr))
    if got[0] != got[1]:
        with open("fuzz-%d.rul" % seed, "w") as f:
            f.write(text)
        with open("fuzz-%d.bin" % seed, "wb") as f:
            f.write(data)
        return "DIFF", "%r %r" % (got[0][:2], got[1][:2])
    return "same", str(got[0][0])


def main():
    old, new = (os.path.abspath(p) for p in sys.argv[1:3])
    first = int(sys.argv[3]) if len(sys.argv) > 3 else 0
    count = int(sys.argv[4]) if len(sys.argv) > 4 else 2000
    seeds = range(first, first + count)
    tally, exits, shown = {}, {}, 0
    with ProcessPoolExecutor(os.cpu_count()) as pool:
        for seed, (kind, note) in zip(seeds, pool.map(one, [old] * count, [new] * count, seeds, chunksize=20)):
            tally[kind] = tally.get(kind, 0) + 1
            if kind == "same":
                exits[note] = exits.get(note, 0) + 1
            elif shown < 8 or kind == "DIFF":
                shown += 1
                print(kind, seed, note)
    print(tally, "exit codes of the same:", exits)
    sys.exit(1 if tally.get("DIFF") else 0)


if __name__ == "__main__":
    main()
