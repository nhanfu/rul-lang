#!/usr/bin/env python3
"""Times each arena / constant data microbenchmark against the same work in C.

usage: run.py [--runs=N] [--build=DIR] [--only=name,name]
Needs rux/build (sh rux/bootstrap.sh) and gcc. A .rux or .rul file is built with rulc --dev
(run-time checks kept, no proof), the .c file of the same name with -O2 and -O3. The outputs must be equal."""
import os, subprocess, sys, tempfile, time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(HERE)))
opt = dict(a.lstrip('-').split('=', 1) for a in sys.argv[1:])
runs = int(opt.get('runs', 5))
build = opt.get('build', os.path.join(ROOT, 'rux', 'build'))
only = opt.get('only')
names = sorted(f.rsplit('.', 1)[0] for f in os.listdir(HERE) if f.endswith(('.rux', '.rul')))
if only:
    names = [n for n in names if n in only.split(',')]

def best(cmd):
    times, out = [], None
    for _ in range(runs):
        t = time.perf_counter()
        p = subprocess.run([cmd], capture_output=True)
        times.append(time.perf_counter() - t)
        out_bytes = p.stdout
        # a Rux program also writes the 8 bytes of the value its entry function returns
        if cmd.endswith('.rux.bin') and out_bytes.endswith(bytes(8)):
            out_bytes = out_bytes[:-8]
        r = (p.returncode, out_bytes)
        assert out is None or out == r, cmd
        out = r
    return sorted(times)[len(times) // 2] * 1000, out

bad = 0
with tempfile.TemporaryDirectory() as tmp:
    print(f'{"benchmark":24}{"rux":>9}{"gcc -O2":>9}{"gcc -O3":>9}{"/O2":>7}{"/O3":>7}')
    for n in names:
        src = os.path.join(HERE, n + '.rux')
        if not os.path.exists(src):
            src = os.path.join(HERE, n + '.rul')
        rx = os.path.join(tmp, n + '.rux.bin')
        subprocess.run([os.path.join(build, 'rulc'), '--dev', src, rx], check=True, capture_output=True)
        res = [best(rx)]
        for o in ('-O2', '-O3'):
            exe = os.path.join(tmp, n + o)
            subprocess.run(['gcc', o, '-o', exe, os.path.join(HERE, n + '.c')], check=True)
            res.append(best(exe))
        same = res[0][1] == res[1][1] == res[2][1] and res[0][1][0] == 0
        bad += not same
        t = [r[0] for r in res]
        print(f'{n:24}{t[0]:9.1f}{t[1]:9.1f}{t[2]:9.1f}{t[0] / t[1]:7.2f}{t[0] / t[2]:7.2f}'
              + ('' if same else f'  OUTPUT DIFFERS {[r[1] for r in res]}'), flush=True)
sys.exit(1 if bad else 0)
