#!/usr/bin/env python3
# selfhost/golden/tier2/make_bits.py: the Tier 2 goldens (<name>.bits, <name>.exit) from the ORACLE.
# Usage: python3 -I make_bits.py <oracle rul binary> [name ...]
# For each programs/<name>.rul: the arena file arena/<name>.bin is split into data/arena_<k>.bin (one
# file per declared arena, as `rul run` loads them), the oracle runs `rul run --tier2-bits` in an
# empty temporary directory, and its `[RUL RUN TIER2 BITS] 0x...` line and exit code are written.
# The oracle must print that line (the build of commit b71a726 or later). Nothing here runs the Rul
# executor: the Rul output is compared to these files by check_tier2.sh, never the other way round.
# The Tier 0 bits (<name>.tier0.bits, not a golden for Tier 2) come from `rul run --tier0`.
import os
import re
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
PROG = os.path.join(HERE, "programs")


def arena_lens(src):
    return [int(m.group(2)) for m in re.finditer(r"^arena (\d+) len=(\d+)", src, re.M)]


def run(oracle, args, cwd):
    p = subprocess.run([oracle] + args, cwd=cwd, stdin=subprocess.DEVNULL,
                       stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    return p.returncode, p.stdout.decode("utf-8", "replace")


def one(oracle, name):
    with open(os.path.join(PROG, name + ".rul")) as f:
        src = f.read()
    lens = arena_lens(src)
    with open(os.path.join(HERE, "arena", name + ".bin"), "rb") as f:
        blob = f.read()
    with tempfile.TemporaryDirectory() as d:
        os.makedirs(os.path.join(d, "data"))
        off = 0
        for k, n in enumerate(lens):
            with open(os.path.join(d, "data", f"arena_{k}.bin"), "wb") as f:
                f.write(blob[off:off + 8 * n])
            off += 8 * n
        if off != len(blob):
            raise SystemExit(f"{name}: arena file has {len(blob)} bytes, program declares {off}")
        with open(os.path.join(d, "p.rul"), "w") as f:
            f.write(src)
        rc, out = run(oracle, ["run", "--tier2-bits", "p.rul"], d)
        m = re.findall(r"\[RUL RUN TIER2 BITS\] 0x([0-9a-f]{16})", out)
        if rc != 0 or len(m) != 1:
            raise SystemExit(f"{name}: oracle rc={rc}, bits lines={len(m)}\n{out}")
        bits = m[0]
        rc0, out0 = run(oracle, ["run", "--tier0", "p.rul"], d)
        m0 = re.search(r"bits=0x([0-9a-f]{16})", out0)
    with open(os.path.join(HERE, name + ".bits"), "w") as f:
        f.write(bits + "\n")
    with open(os.path.join(HERE, name + ".exit"), "w") as f:
        f.write("0\n")
    if m0:
        with open(os.path.join(HERE, name + ".tier0.bits"), "w") as f:
            f.write(m0.group(1) + "\n")
    print(f"{name}: {bits} exit {rc}")


def main():
    oracle = sys.argv[1]
    names = sys.argv[2:]
    if not names:
        names = sorted(f[:-4] for f in os.listdir(PROG) if f.endswith(".rul"))
    for name in names:
        one(oracle, name)


if __name__ == "__main__":
    main()
