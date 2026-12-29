#!/usr/bin/env python3
"""Microbenchmarks of the control flow and call opcodes: each op_control/NAME.rux against NAME.c.

usage: op_control.py [--reps=N] [--only=a,b] [--rux-build=DIR] [--extra=NAME=DIR ...]

Build the Rux toolchain first (sh rux/bootstrap.sh). The programs are written by op_control/gen.py. A run
stops when a Rux program and its C version print different values.
"""
import os, statistics, subprocess, sys, time

here = os.path.dirname(os.path.abspath(__file__))
repo = os.path.dirname(os.path.dirname(here))
NAMES = ["loop", "loop_bound", "if_else", "if_min", "if_expr", "br_exit", "br_table", "call_small", "call_big",
         "call_loop", "call_args4", "call_return", "recursion", "call_indirect", "call_indirect_same"]


def main():
    opts = dict(a[2:].split("=", 1) for a in sys.argv[1:] if a.startswith("--") and not a.startswith("--extra="))
    extra = [a[len("--extra="):].split("=", 1) for a in sys.argv[1:] if a.startswith("--extra=")]
    reps = int(opts.get("reps", 5))
    out = opts.get("out", "/tmp/op-control")
    os.makedirs(out, exist_ok=True)
    build = os.path.abspath(opts.get("rux-build", os.path.join(repo, "rux", "build")))
    names = opts["only"].split(",") if "only" in opts else NAMES
    columns, rows = None, []
    for n in names:
        src = os.path.join(here, "op_control", n)
        builds = [("gcc -O2", ["gcc", "-O2", src + ".c"]), ("gcc -O3", ["gcc", "-O3", src + ".c"]),
                  ("clang -O2", ["clang", "-O2", src + ".c"])]
        for name, d in [("rux", build)] + extra:
            builds.append((name, [os.path.join(os.path.abspath(d), "rulc"), "--dev", src + ".rux"]))
        times, outputs = {}, {}
        for name, cmd in builds:
            exe = os.path.join(out, n + "." + "".join(c if c.isalnum() else "_" for c in name))
            cmd = cmd + ([exe] if cmd[0].endswith("rulc") else ["-o", exe])
            r = subprocess.run(cmd, capture_output=True, text=True)
            if r.returncode != 0:
                sys.exit(f"{n}: {name} does not build:\n{r.stdout}{r.stderr}"[:2000])
            ts = []
            for _ in range(reps):
                t = time.perf_counter()
                p = subprocess.run([exe], capture_output=True)
                ts.append(time.perf_counter() - t)
                if p.returncode != 0:
                    sys.exit(f"{n}: {name} exits with {p.returncode}: {p.stderr[:300]}")
            times[name], outputs[name] = statistics.median(ts), p.stdout
        first = next(iter(outputs))
        for name, o in outputs.items():
            if o != outputs[first]:
                sys.exit(f"{n}: {name} prints {o!r}, {first} prints {outputs[first]!r}")
        columns = columns or list(times)
        rows.append((n, times))
        best = min(times[c] for c in ("gcc -O2", "gcc -O3", "clang -O2"))
        print(f"{n:20s} " + "  ".join(f"{c}={times[c] * 1000:.0f}" for c in columns) + f"  rux/best={times['rux'] / best:.2f}", flush=True)
    print("\n| program | " + " | ".join(columns) + " | rux / best C |")
    print("|---|" + "---:|" * (len(columns) + 1))
    for n, t in rows:
        best = min(t[c] for c in ("gcc -O2", "gcc -O3", "clang -O2"))
        print(f"| {n} | " + " | ".join(f"{t[c] * 1000:.0f} ms" for c in columns) + f" | {t['rux'] / best:.2f} |")


if __name__ == "__main__":
    main()
