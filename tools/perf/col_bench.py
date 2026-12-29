#!/usr/bin/env python3
"""Microbenchmarks of the columnar opcodes: each .rul kernel against the same kernel in C++.

usage: col_bench.py WORK_DIR LABEL=BUILD_DIR... [--runs=N]

Writes the kernels and the data file (COL_N elements an arena, default 262144) to WORK_DIR, builds every
kernel with the asm, vfy and x64 of each rux/build directory, builds col_ref.cpp with g++ -O2 and -O3
(AVX2, no contraction, no C library start) and prints the median run time of each, in microseconds. Every
program must print the same bits as the first one built. col_time.c starts the programs.
"""
import os, random, struct, subprocess, sys

N = int(os.environ.get("COL_N", "262144"))

def node(name, op, lane, rest):
    return "node $%s = %s %s fg=1 pol=simd %s" % (name, op, lane, rest)

def inp(name, k):
    return node(name, "ArenaInput", "f64x8", "tok=read(%d,1) a=%d b=0" % (k, k))

def const(name, v):
    return node(name, "ConstF64", "f64x1", "const=%r" % v)

def bin_(name, op, x, y, lane="f64x8"):
    return node(name, op, lane, "a=$%s b=$%s" % (x, y))

def un(name, op, x):
    return node(name, op, "f64x8", "a=$%s b=0" % x)

def red(name, op, x):
    return node(name, op, "f64x1", "a=$%s b=0" % x)

def prog(nodes, n, out="s", proofs=(), cap="0x0", arenas=3, mut=False):
    head = ["cap %s" % cap]
    for k in range(arenas):
        head.append("arena %d len=%d lane=f64x8%s" % (k, n, " mut=true" if mut and k == 0 else ""))
    return "\n".join(head + list(proofs) + nodes + ["output $%s" % out]) + "\n"

def kernels(n):
    a, b = inp("a", 0), inp("b", 1)
    s = lambda x: red("s", "ReduceSum", x)
    k = {}
    k["sum"] = prog([a, s("a")], n)
    k["const"] = prog([a, const("k", 2.5), bin_("x", "Add", "a", "k"), s("x")], n)
    k["slice"] = prog([a, node("x", "ArenaSlice", "f64x8", "proof=1 a=$a b=0"), s("x")], n,
                      proofs=["proof 1 rule=slice_bounds target=0 lo=8 hi=%d witness=0" % n])
    k["mutate"] = prog([a, b, bin_("x", "Add", "a", "b"),
                        node("m", "ArenaMutate", "f64x8", "tok=consume(0,1) a=0 b=$x"), s("m")], n, mut=True)
    for op in ["Add", "Sub", "Mul", "Div", "Min", "Max"]:
        k[op.lower()] = prog([a, b, bin_("x", op, "a", "b"), s("x")], n)
    for op in ["Abs", "Sqrt", "Floor", "Ceil", "Ln", "Exp"]:
        k[op.lower()] = prog([a, un("x", op, "a"), s("x")], n)
    k["fma"] = prog([a, b, node("x", "Fma", "f64x8", "a=$a b=$b c=$a"), s("x")], n)
    for op in ["CmpGt", "CmpLt", "CmpEq"]:
        k[op.lower()] = prog([a, b, bin_("m", op, "a", "b", "maskx8"), bin_("x", "SelectZero", "m", "a"), s("x")], n)
    for op in ["MaskAnd", "MaskOr"]:
        k[op.lower()] = prog([a, b, const("k", 3.0), const("j", 7.0),
                              bin_("m", "CmpGt", "a", "k", "maskx8"), bin_("q", "CmpLt", "b", "j", "maskx8"),
                              bin_("r", op, "m", "q", "maskx8"), bin_("x", "SelectZero", "r", "a"), s("x")], n)
    k["select"] = prog([a, b, const("k", 5.0), bin_("m", "CmpGt", "a", "k", "maskx8"),
                        bin_("x", "SelectZero", "m", "b"), s("x")], n)
    k["filter"] = prog([a, b, const("k", 5.0), bin_("m", "CmpGt", "a", "k", "maskx8"),
                        bin_("x", "FilterCompact", "m", "b"), s("x")], n)
    k["gather"] = prog([a, inp("i", 2), node("x", "Gather", "f64x8", "proof=1 a=$a b=$i"), s("x")], n,
                       proofs=["proof 1 rule=gather_bounds target=0 lo=0 hi=%d witness=1" % n])
    k["reducemax"] = prog([a, red("s", "ReduceMax", "a")], n)
    k["reducemin"] = prog([a, red("s", "ReduceMin", "a")], n)
    k["ring"] = prog([a, red("t", "ReduceSum", "a"), red("s", "RingEnqueue", "t")], n, cap="NET_RING")
    k["assert"] = prog([a, red("t", "ReduceSum", "a"), red("s", "AssertContract", "t")], n)
    # a longer expression, the usual shape of a column kernel
    k["chain"] = prog([a, b, const("k", 1.5), bin_("x", "Mul", "a", "k"), bin_("y", "Add", "x", "b"),
                       bin_("z", "Sub", "y", "a"), bin_("w", "Mul", "z", "z"), bin_("v", "Div", "w", "b"),
                       const("t", 5.0), bin_("m", "CmpGt", "a", "t", "maskx8"), bin_("u", "SelectZero", "m", "v"),
                       s("u")], n)
    return k

def data(path, n):
    r = random.Random(7)
    a = [r.uniform(0.5, 10.0) for _ in range(n)]
    b = [r.uniform(0.5, 10.0) for _ in range(n)]
    idx = [float(r.randrange(n)) for _ in range(n)]
    with open(path, "wb") as f:
        for col in (a, b, idx):
            f.write(struct.pack("<%dd" % n, *col))

def build_rul(tools, src, out):
    """asm | vfy | x64 of one .rul file"""
    with open(src, "rb") as f:
        x = f.read()
    for t in ("asm", "vfy", "x64"):
        p = subprocess.run([os.path.join(tools, t)], input=x, capture_output=True)
        if p.returncode:
            raise SystemExit("%s failed on %s: %s" % (t, src, p.stderr.decode()[:400]))
        x = p.stdout
    with open(out, "wb") as f:
        f.write(x)
    os.chmod(out, 0o755)

HERE = os.path.dirname(os.path.abspath(__file__))


def references(work):
    flags = ["-mavx2", "-mfma", "-ffp-contract=off", "-fno-math-errno", "-fno-exceptions", "-fno-rtti",
             "-fno-stack-protector", "-static"]
    src = os.path.join(HERE, "col_ref.cpp")
    for o in ("2", "3"):
        subprocess.run(["g++", "-O" + o] + flags + ["-nostdlib", src, "-o", os.path.join(work, "ref_O" + o)],
                       check=True)
        # ln and exp need the C library: that binary keeps its start-up, measured apart
        subprocess.run(["g++", "-O" + o] + flags + ["-DLIBM", src, "-o", os.path.join(work, "refm_O" + o), "-lm"],
                       check=True)
    subprocess.run(["gcc", "-O2", "-static", os.path.join(HERE, "col_time.c"), "-o", os.path.join(work, "col_time")],
                   check=True)


def main():
    runs = next((int(a[7:]) for a in sys.argv if a.startswith("--runs=")), 300)
    args = [a for a in sys.argv[1:] if not a.startswith("--runs=")]
    work = os.path.abspath(args[0])
    builds = [a.split("=", 1) for a in args[1:]]
    os.makedirs(work, exist_ok=True)
    references(work)
    data_file = os.path.join(work, "data.bin")
    data(data_file, N)
    for name, text in kernels(N).items():
        src = os.path.join(work, name + ".rul")
        open(src, "w").write(text)
        for label, tools in builds:
            build_rul(tools, src, os.path.join(work, "%s.%s" % (name, label)))

    def run(cmd):
        return subprocess.run(cmd, capture_output=True, check=True).stdout

    def time(cmd):
        return float(run([os.path.join(work, "col_time"), str(runs)] + cmd).split()[0])

    ref = lambda m, o: os.path.join(work, "ref%s_O%s" % (m, o))
    start = time([ref("m", "2"), "sum", data_file, "8"]) - time([ref("", "2"), "sum", data_file, "8"])
    print("N=%d, %d runs, median microseconds (a run includes about the same process start-up)" % (N, runs))
    print("%-10s %8s %8s" % ("kernel", "g++-O2", "g++-O3") + "".join(" %8s" % label for label, _ in builds))
    for k in kernels(N):
        m = "m" if k in ("ln", "exp") else ""
        cmds = [[ref(m, o), k, data_file, str(N)] for o in ("2", "3")]
        cmds += [[os.path.join(work, "%s.%s" % (k, label)), data_file] for label, _ in builds]
        want = run(cmds[2] if builds else cmds[0])
        for c in cmds:
            if k not in ("ln", "exp") or c[0] != ref(m, c[0][-1]):
                assert run(c) == want, (k, c)
        row = [time(c) for c in cmds]
        if m:
            row[0] -= start
            row[1] -= start
        print("%-10s " % k + " ".join("%8.0f" % v for v in row), flush=True)


if __name__ == "__main__":
    main()
