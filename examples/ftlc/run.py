#!/usr/bin/env python3
"""Builds each Rux port and its C++ original, checks that they print the same text, and times them.

usage: run.py FTLC_CHECKOUT [--ftlc=PATH] [--reps=N] [--rux-build=DIR] [--only=a,b] [--ceiling] [--extra=NAME=DIR ...]

Build the Rux toolchain first (sh rux/bootstrap.sh). The C++ side needs g++ 14 or later, or
CXX=clang++ with clang 18 (ftlc's headers ask for it). A module with asm/<module>.S (x86-64, needs gcc, AVX2
and BMI2) gets an "asm" column, and "asm plain" when the source has a PLAIN variant: the same instructions
as the C++ source asks for (doc/design/perf-asm.md). --ftlc adds the ftlc compiler as a C++ column. --extra adds a column for another Rux
toolchain (a rux/build directory), so a change to the backend can be compared with the current one.
--ceiling adds two columns for the .rul of the Rux program translated to C (tools/perf/rul2c.py) and built
with clang -O2: "IR->C" as it is, and "IR->C+b" with the builtins that Rux lacks put in by
tools/perf/builtins_sim.py. They show what an optimising backend, and then the language, would give.
"""
import os, re, statistics, subprocess, sys, time

here = os.path.dirname(os.path.abspath(__file__))
repo = os.path.dirname(os.path.dirname(here))
MODS = sorted(m for m in os.listdir(here) if os.path.isfile(os.path.join(here, m, m + ".rux")))


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    opts = dict(a[2:].split("=", 1) for a in sys.argv[1:] if a.startswith("--") and "=" in a and not a.startswith("--extra="))
    ceiling = "--ceiling" in sys.argv
    extra = [a[len("--extra="):].split("=", 1) for a in sys.argv[1:] if a.startswith("--extra=")]
    if not args:
        sys.exit(__doc__)
    ftlc_src = os.path.join(os.path.abspath(args[0]), "src")
    reps = int(opts.get("reps", 5))
    out = opts.get("out", "/tmp/ftlc-bench")
    os.makedirs(out, exist_ok=True)
    build = os.path.abspath(opts.get("rux-build", os.path.join(repo, "rux", "build")))
    cxx = os.environ.get("CXX", "g++-14")
    mods = opts["only"].split(",") if "only" in opts else MODS
    columns = []
    rows = []
    for m in mods:
        d = os.path.join(here, m)
        main_cpp = os.path.join(d, "cpp", "harness.cpp" if m == "intarith" else "main.cpp")
        inc = ["-I", os.path.join(d, "cpp", "shim")] if m == "intarith" else []
        inc += ["-I", ftlc_src]
        tag = os.path.basename(cxx).split("-")[0]
        builds = [(tag + " -O2", [cxx, "-std=c++23", "-O2", "-w"] + inc + [main_cpp]),
                  (tag + " -O3", [cxx, "-std=c++23", "-O3", "-w"] + inc + [main_cpp])]
        if "ftlc" in opts:
            builds.append(("ftlc", [opts["ftlc"], "-std=c++23", "-O3", "-w"] + inc + [main_cpp]))
        src = os.path.join(d, m + ".rux")
        asm = os.path.join(d, "asm", m + ".S")
        # the proved build; a port that the proof does not accept yet is built with --dev
        builds.append(("rux", [os.path.join(build, "ruxc"), src]))
        if os.path.isfile(asm):
            gas = ["gcc", "-nostdlib", "-static", "-no-pie", asm]
            builds.append(("asm", gas))
            with open(asm) as f:
                if re.search(r"#ifn?def PLAIN", f.read()):
                    builds.append(("asm plain", gas + ["-DPLAIN"]))
        for name, dirname in extra:
            builds.append((name, [os.path.join(os.path.abspath(dirname), "ruxc"), "--dev", src]))
        if ceiling:
            perf = os.path.join(repo, "tools", "perf")
            with open(src) as f:
                rul = subprocess.run([os.path.join(build, "rux"), m], stdin=f, capture_output=True, text=True, check=True).stdout
            c = subprocess.run([sys.executable, os.path.join(perf, "rul2c.py")], input=rul, capture_output=True, text=True, check=True).stdout
            sim = subprocess.run([sys.executable, os.path.join(perf, "builtins_sim.py"), m], input=c, capture_output=True, text=True, check=True).stdout
            for name, text, tag in (("IR->C", c, "ir"), ("IR->C+b", sim, "sim")):
                path = os.path.join(out, f"{m}.{tag}.c")
                open(path, "w").write(text)
                builds.append((name, ["clang", "-O2", "-fwrapv", "-w", path]))
        times, outputs = {}, {}
        for name, cmd in builds:
            exe = os.path.join(out, m + "." + re.sub(r"[^A-Za-z0-9]", "_", name))
            cmd = cmd + ([exe] if cmd[0].endswith("ruxc") else ["-o", exe])
            r = subprocess.run(cmd, capture_output=True, text=True)
            if r.returncode != 0 and name == "rux":
                print(f"{m}: not proved, built with --dev", file=sys.stderr)
                r = subprocess.run(cmd[:1] + ["--dev"] + cmd[1:], capture_output=True, text=True)
            if r.returncode != 0:
                print(f"{m}: {name} does not build:\n{r.stdout}{r.stderr}"[:2000], file=sys.stderr)
                continue
            ts = []
            for _ in range(reps):
                t = time.perf_counter()
                p = subprocess.run([exe], capture_output=True)
                ts.append(time.perf_counter() - t)
                if p.returncode != 0:
                    sys.exit(f"{m}: {name} exits with {p.returncode}: {p.stderr[:300]}")
            times[name], outputs[name] = statistics.median(ts), p.stdout
        first = next(iter(outputs))
        for name, o in outputs.items():
            if o != outputs[first]:
                sys.exit(f"{m}: {name} prints {o!r}, {first} prints {outputs[first]!r}")
        at = 0
        for c in times:
            if c not in columns:
                columns.insert(at, c)
            at = columns.index(c) + 1
        rows.append((m, times, outputs[first].decode().strip()))
    print("| module | " + " | ".join(columns) + " | rux / C++ -O2 |")
    print("|---|" + "---:|" * (len(columns) + 1))
    for m, t, _ in rows:
        cells = [f"{t[c] * 1000:.0f} ms" if c in t else "-" for c in columns]
        print(f"| {m} | " + " | ".join(cells) + f" | {t['rux'] / t[columns[0]]:.1f}x |")
    print("outputs: " + ", ".join(f"{m}={o}" for m, _, o in rows))


if __name__ == "__main__":
    main()
