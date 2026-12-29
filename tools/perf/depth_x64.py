#!/usr/bin/env python3
"""Differential test of the call stack limits of two Rux x86_64 toolchains.

usage: depth_x64.py OLD_BUILD_DIR NEW_BUILD_DIR [first_seed [count]]

Each program mixes functions on call cycles, functions with @depth(N), a function with a switch and small
helpers that are on no cycle, and recurses to about 4096 frames or 1048576 frame units. The functions write a
byte before and after each call they make, so both the exit code (70, 78 or none) and the call that traps
must be the same in both toolchains. A failing program is kept as depth-SEED.rux in the current directory.
"""
import os, random, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor


def pad(r, n, x):
    return [f"  {x} = {x} * {r.randrange(3, 99)} + {r.randrange(99)}" for _ in range(n)]


def say(c, indent="  "):
    return [f"{indent}outb[0] = u8({ord(c)})", f"{indent}sys_write(1, outb, 0, 1)"]


def program(seed):
    r = random.Random(seed)
    text = ["cap STDIO | DIVERGE", "", "arena outb: u8 slot 0 len 1", "arena arr: i64 slot 1 len 16", ""]
    helpers = []
    for i in range(r.randrange(2, 7)):
        # a helper may call earlier helpers: copies inside copies
        body = ["  var y = x"] + pad(r, r.choice([0, 1, 3, 10, 30]), "y")
        if r.random() < 0.3:
            body += say("abcdefgh"[i])
        for h in r.sample(helpers, min(len(helpers), r.randrange(0, 3))):
            if r.random() < 0.4:
                body += [f"  if (y & {r.choice([1, 3])}) == 0 {{", f"    y += {h}(y, x)", "  }"]
            else:
                body += [f"  y ^= {h}(y, {i})"]
        if r.random() < 0.3:
            body += [f"  arr[y & 15] += x"]
        bound = f" @depth({r.randrange(9, 60)})" if r.random() < 0.08 else ""
        text += [f"fn h{i}(x: i64, k: i64) -> i64{bound} {{"] + body + ["  return y + k", "}", ""]
        helpers.append(f"h{i}")
    n = r.randrange(1, 4)
    names = [f"r{i}" for i in range(n)]
    deep = r.random() < 0.35
    big = r.random() < 0.5
    for i, name in enumerate(names):
        bound = ""
        if deep and r.random() < 0.6:
            bound = f" @depth({r.choice([5, 60, 1000, 4000, 4096])})"
        body = ["  var y = n"] + pad(r, r.choice([40, 60, 90, 130, 200] if big else [0, 2, 10, 25]), "y")
        body += ["  if n < 1 {"] + say("0", "    ") + ["    return y", "  }"]
        if r.random() < 0.25:
            body += ["  switch y & 7 {"] + [f"    {j} => {{ y += {r.randrange(99)} }}" for j in range(7)] + ["    else => {}", "  }"]
        for _ in range(r.randrange(0, 4)):
            h = r.choice(helpers)
            call = [f"{h}(y, n)"]
            if r.random() < 0.3:
                body += [f"  if (n & {r.choice([1, 3, 7])}) == 0 {{"] + say("i", "    ") + [f"    y += {call[0]}", "  }"]
            elif r.random() < 0.25:
                body += [f"  var i{len(body)} = 0", f"  while i{len(body)} < 3 {{", f"    y ^= {call[0]}", f"    i{len(body)} += 1", "  }"]
            else:
                body += say("<") + [f"  y += {call[0]}"] + say(">")
        body += say("RST"[i]) + [f"  y += {r.choice(names)}(n - 1, y)"]
        if r.random() < 0.3:
            body += [f"  y += {r.choice(helpers)}(y, y)"]
        if r.random() < 0.2:
            body += ["  if n < 3 {", f"    y += {r.choice(names)}(n - 2, y)", "  }"]
        text += [f"fn {name}(n: i64, k: i64) -> i64{bound} {{"] + body + ["  return y ^ k", "}", ""]
    text += ["fn top(n: i64) -> i64 {", f"  return {r.choice(names)}(n, 1) + {r.choice(helpers)}(n, 2)", "}", "", "entry fn main() -> i64 {", "  var s = 0"]
    for _ in range(r.randrange(1, 4)):
        level = r.choice([3, 50, r.randrange(900, 1100), r.randrange(4080, 4100), r.randrange(4090, 4097), 100000])
        text += say("m") + [f"  s = s * 31 + {r.choice(['top(%d)', names[0] + '(%d, 5)', names[-1] + '(%d, 6)']) % level}"]
    text += ["  s = s ^ arr[3]", "  outb[0] = u8(48 + (s & 63))", "  sys_write(1, outb, 0, 1)", "  return (s >> 6) & 63", "}", ""]
    return "\n".join(text)


def run(build, src, out):
    c = subprocess.run([os.path.join(build, "rulc"), "--dev", src, out], capture_output=True, text=True, timeout=300)
    if c.returncode != 0:
        return ("compile", c.stderr[-500:])
    try:
        p = subprocess.run([out], capture_output=True, timeout=30)
    except subprocess.TimeoutExpired:
        return ("timeout",)
    finally:
        os.remove(out)
    return (p.returncode, p.stdout, p.stderr)


def one(job):
    old, new, seed, tmp = job
    src = os.path.join(tmp, f"depth-{seed}.rux")
    text = program(seed)
    open(src, "w").write(text)
    a = run(old, src, os.path.join(tmp, f"old-{seed}"))
    b = run(new, src, os.path.join(tmp, f"new-{seed}"))
    if a != b:
        open(f"depth-{seed}.rux", "w").write(text)
        return seed, "DIFF", f"old={a[0]} {len(a[-1])} {str(a[1])[-60:]}\nnew={b[0]} {str(b[1])[-60:]}"
    return seed, a[0], a[1] if a[0] == "compile" else ""


def main():
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    first = int(sys.argv[3]) if len(sys.argv) > 3 else 1
    count = int(sys.argv[4]) if len(sys.argv) > 4 else 300
    seen, bad = {}, 0
    with tempfile.TemporaryDirectory() as tmp, ThreadPoolExecutor(2) as pool:
        for seed, what, more in pool.map(one, [(sys.argv[1], sys.argv[2], s, tmp) for s in range(first, first + count)]):
            seen[what] = seen.get(what, 0) + 1
            if what in ("DIFF", "compile"):
                bad += 1
                if bad < 4:
                    print(seed, what, more)
    print("exit codes:", ", ".join(f"{k}: {v}" for k, v in sorted(seen.items(), key=str)))
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
