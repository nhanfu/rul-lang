#!/usr/bin/env python3
"""Differential test of f64 code with control flow and calls on two Rux x86_64 toolchains.

usage: fuzz_float.py REF_BUILD_DIR NEW_BUILD_DIR [first_seed [count]]

Each program keeps f64 values in variables across ifs, loops, switches, direct calls and calls through a table,
and compares them, NaN and -0.0 included. Standard output and the exit code must be the same. The best reference
is a build without the optimizing generator: copy rux/ and stdlib/, set `opt = 0` in rux/x64.rux and run
rux/bootstrap.sh. A failing program is kept as fuzz-SEED.rux in the current directory.
"""
import os, random, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor

CONSTS = ["0.0", "-0.0", "1.0", "-1.0", "0.5", "1.5", "3.0", "0.1", "255.0", "1000000.25", "-2.5"]
FS = ["p", "q", "r", "w"]


class Gen:
    def __init__(self, seed):
        self.r = random.Random(seed)
        self.loops = 0

    def f(self):
        return self.r.choice(FS) if self.r.random() < 0.8 else self.r.choice(CONSTS)

    def cond(self):
        r = self.r
        if r.random() < 0.8:
            a, b = r.choice(FS), self.f()
            c = f"{a} {r.choice(['<', '>', '<=', '>=', '==', '!='])} {b}"
            return f"!({c})" if r.random() < 0.2 else c
        return f"s & {r.choice([1, 3, 7])} {r.choice(['==', '!=', '<'])} {r.randrange(3)}"

    def stmt(self, depth, pad, fid):
        r = self.r
        k = r.randrange(12)
        x = r.choice(FS)
        if k == 0:
            y = self.f()
            op = r.choice(["+", "-", "*", "/"])
            return [f"{pad}{x} = {self.f()} {op} {y}"]
        if k == 1:
            return [f"{pad}{x} = {self.f()}"]
        if k == 2:
            return [f"{pad}{x} = f64((s >> {r.randrange(8)}) & 1023)"]
        if k == 3:
            # keep the values where i64() takes them
            return [f"{pad}if !({x} < 1000000.0) {{ {x} = 3.5 }}", f"{pad}if !({x} > -1000000.0) {{ {x} = -1.25 }}"]
        if k == 4:
            return [f"{pad}s = s * 31 + i64({self.cond()})"]
        if k == 5 and depth < 3:
            out = [f"{pad}if {self.cond()} {{"]
            out += self.block(depth + 1, pad + "  ", fid, r.randrange(1, 4))
            if r.random() < 0.6:
                out += [f"{pad}}} else {{"]
                out += self.block(depth + 1, pad + "  ", fid, r.randrange(1, 3))
            return out + [f"{pad}}}"]
        if k == 6 and depth < 2 and self.loops < 2:
            i = f"i{self.loops}"
            self.loops += 1
            n = r.randrange(1, 7)
            out = [f"{pad}{i} = 0", f"{pad}while {i} < {n} @bound({n}) {{"]
            out += self.block(depth + 1, pad + "  ", fid, r.randrange(1, 5))
            return out + [f"{pad}  {i} += 1", f"{pad}}}"]
        if k == 7 and depth < 2:
            out = [f"{pad}switch s & 7 {{"]
            for case in range(r.randrange(2, 6)):
                out += [f"{pad}  {case} => {{"] + self.block(depth + 1, pad + "    ", fid, 1) + [f"{pad}  }}"]
            return out + [f"{pad}  else => {{ s += 1 }}", f"{pad}}}"]
        if k == 8 and fid > 4:
            return [f"{pad}s = s * 7 + call ops[s & 3](s & 255, i64({r.choice(FS)} > {self.f()}))"]
        if k == 9 and fid > 0:
            return [f"{pad}s = s * 7 + f{r.randrange(fid)}(s & 255, b)"]
        return [f"{pad}{x} = {x} + {self.f()} * 0.5"]

    def block(self, depth, pad, fid, n):
        out = []
        for _ in range(n):
            out += self.stmt(depth, pad, fid)
        return out

    def func(self, fid):
        self.loops = 0
        body = self.block(0, "  ", fid, self.r.randrange(4, 14))
        head = [f"fn f{fid}(a: i64, b: i64) -> i64 {{", "  var s = a * 1000003 + b", "  var p = f64(a & 1023)",
                "  var q = f64(b & 1023) - 2.5", f"  var r = {self.r.choice(CONSTS)}",
                f"  var w = {self.r.choice(CONSTS)} / {self.r.choice(CONSTS)}"]
        head += [f"  var i{k} = 0" for k in range(self.loops)]
        tail = []
        for x in FS:
            tail += [f"  if !({x} < 1000000.0) {{ {x} = 3.5 }}", f"  if !({x} > -1000000.0) {{ {x} = -1.25 }}",
                     f"  s = s * 1009 + i64({x} * 1024.0)"]
        return head + body + tail + ["  return s & 1048575", "}", ""]

    def program(self):
        text = ["cap DIVERGE | STDIO", "", "arena outb: u8 slot 0 len 32", ""]
        for i in range(4):
            text += self.func(i)
        text += ["fntable ops = [f0, f1, f2, f3]", ""]
        n = self.r.randrange(6, 9)
        for i in range(4, n):
            text += self.func(i)
        text += ["fn show(x: i64) -> i64 {", "  var i = 0", "  var v = x", "  while i < 16 @bound(16) {",
                 "    if 0 <= 15 - i {", "      if 15 - i < len(outb) {", "        outb[15 - i] = u8(48 + (v & 15))",
                 "      }", "    }", "    v = v >> 4", "    i += 1", "  }", "  outb[16] = u8(10)",
                 "  sys_write(1, outb, 0, 17)", "  return 0", "}", "", "entry fn main() -> i64 {"]
        for i in range(n):
            for _ in range(2):
                text.append(f"  show(f{i}({self.r.randrange(1000)}, {self.r.randrange(1000)}))")
        return "\n".join(text + ["  return 0", "}", ""])


def run(build, path, exe):
    c = subprocess.run([os.path.join(build, "ruxc"), "--dev", path, exe], capture_output=True, timeout=300)
    if c.returncode:
        return ("compile", c.returncode, c.stderr[-300:])
    p = subprocess.run([exe], capture_output=True, timeout=60)
    return (p.returncode, p.stdout)


def one(args):
    ref, new, seed, tmp = args
    path = os.path.join(tmp, "fuzz-%d.rux" % seed)
    text = Gen(seed).program()
    with open(path, "w") as f:
        f.write(text)
    a = run(ref, path, path + ".ref")
    b = run(new, path, path + ".new")
    if a[0] == "compile" and b[0] == "compile":
        return seed, "rejected", a[2].decode(errors="replace")
    if a != b:
        with open("fuzz-%d.rux" % seed, "w") as f:
            f.write(text)
        return seed, "DIFF", "%r %r" % (a[:2], b[:2])
    return seed, "ok" if a[0] == 0 else "trap", ""


def main():
    ref, new = sys.argv[1], sys.argv[2]
    first = int(sys.argv[3]) if len(sys.argv) > 3 else 1
    count = int(sys.argv[4]) if len(sys.argv) > 4 else 200
    tally = {}
    with tempfile.TemporaryDirectory() as tmp, ThreadPoolExecutor(os.cpu_count()) as pool:
        for seed, status, info in pool.map(one, [(ref, new, s, tmp) for s in range(first, first + count)]):
            tally[status] = tally.get(status, 0) + 1
            if status == "DIFF" and tally[status] <= 5:
                print(f"seed {seed}: {info}")
            if status == "rejected" and tally[status] <= 2:
                print(f"seed {seed} rejected by both: {info}")
    print(tally)
    sys.exit(1 if tally.get("DIFF") else 0)


if __name__ == "__main__":
    main()
