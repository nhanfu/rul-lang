#!/usr/bin/env python3
# selfhost/golden/conv/make_cases.py: write the expected results of the converted compiler-test programs
# (selfhost/tests/conv/<stem>/*.rul) from the Rust oracle, target/release/rul, and nothing else.
#   cases.txt: one line per program, TAB-separated: <relpath> <verdict> <exit>
#   red_cases.txt: the same for the programs in red.txt, with the reason as a 4th column
#     verdict: accept | verify: <first verify error line> | parse   (rul check, Rust)
#     exit:    exit code of the Rust AOT binary (rul build, run with empty stdin), or - (not accept, or no binary)
#   out/<stem>/<name>.stdout and .stderr: the output of that binary (only when exit is not -).
#     The binary path in stderr is written as BIN (the loader and panics name the path).
#   nondet.txt: programs whose binary gives different output in two runs (clock, addresses); not compared.
# Programs listed in red.txt (known divergences, see TESTS.md) are written to red_cases.txt, not cases.txt.
# Usage: python3 -I selfhost/golden/conv/make_cases.py   (needs target/release/rul; run with the repo as cwd)
import glob, os, shutil, subprocess, sys, tempfile
R = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..', '..'))
G = os.path.join(R, 'selfhost', 'golden', 'conv')
RUST = os.path.join(R, 'target', 'release', 'rul')
red = {}
rp = os.path.join(G, 'red.txt')
for line in open(rp, encoding='utf-8'):
    if line.strip() and not line.startswith('#'):
        p = line.rstrip('\n').split('\t')
        red[p[0].strip()] = p[1].strip() if len(p) > 1 else ''
env = {'PATH': '/usr/bin:/bin', 'HOME': '/nonexistent', 'LC_ALL': 'C'}
def run(cmd, cwd, stdin=b'', timeout=20):
    try:
        p = subprocess.run(cmd, cwd=cwd, input=stdin, capture_output=True, timeout=timeout, env=env)
        return p.returncode, p.stdout, p.stderr
    except subprocess.TimeoutExpired:
        return 'timeout', b'', b''
out_root = os.path.join(G, 'out')
if os.path.isdir(out_root):
    shutil.rmtree(out_root)
lines = []
red_lines = []
nondet = []
# programs whose result depends on the host network (IPv6 loopback), kept in nondet.txt with that reason
HOSTDEP = {
    'selfhost/tests/conv/v12_macos_macho_kqueue_tests/v12_macos_macho_kqueue_tests_019.rul',
    'selfhost/tests/conv/v12_windows_pe64_wsapoll_tests/v12_windows_pe64_wsapoll_tests_018.rul',
}
n_accept = n_parse = n_verify = n_run = 0
for src in sorted(glob.glob(os.path.join(R, 'selfhost', 'tests', 'conv', '*', '*.rul'))):
    rel = os.path.relpath(src, R)
    stem = os.path.basename(os.path.dirname(src))
    name = os.path.splitext(os.path.basename(src))[0]
    with tempfile.TemporaryDirectory(prefix='mkcases') as d:
        shutil.copy(src, os.path.join(d, 'p.rul'))
        rc, _, err = run([RUST, 'check', 'p.rul'], d)
        first = err.decode('utf-8', 'replace').splitlines()[:1]
        first = first[0] if first else ''
        if rc == 0:
            verdict = 'accept'; n_accept += 1
        elif first.startswith('Error: verify error'):
            verdict = 'verify: ' + first[len('Error: '):]; n_verify += 1
        else:
            verdict = 'parse'; n_parse += 1
        exit_col = '-'
        if verdict == 'accept':
            brc, _, _ = run([RUST, 'build', 'p.rul'], d)
            if brc == 0:
                # one CPU (taskset -c 0): SysCpuCount is the affinity count (as check_conv.py runs it)
                xrc, xo, xe = run(['taskset', '-c', '0', './build/p'], d, stdin=b'')
                yrc, yo, ye = run(['taskset', '-c', '0', './build/p'], d, stdin=b'')
                if rel in HOSTDEP:
                    nondet.append(f'{rel}\tIPv6 loopback bind/connect: the result depends on the host network')
                    continue
                if (xrc, xo, xe) != (yrc, yo, ye):
                    nondet.append(f'{rel}\toutput differs between two runs of the Rust binary')
                    continue
                xe = xe.replace(b'./build/p', b'BIN')
                if xrc != 'timeout':
                    exit_col = str(xrc); n_run += 1
                    od = os.path.join(out_root, stem)
                    os.makedirs(od, exist_ok=True)
                    open(os.path.join(od, name + '.stdout'), 'wb').write(xo)
                    open(os.path.join(od, name + '.stderr'), 'wb').write(xe)
    if rel in red:
        red_lines.append(f'{rel}\t{verdict}\t{exit_col}\t{red[rel]}')
    else:
        lines.append(f'{rel}\t{verdict}\t{exit_col}')
with open(os.path.join(G, 'cases.txt'), 'w', encoding='utf-8') as f:
    f.write('\n'.join(lines) + '\n')
with open(os.path.join(G, 'nondet.txt'), 'w', encoding='utf-8') as f:
    f.write('# Programs whose Rust binary output differs between two runs. Not compared. Columns: <relpath> TAB reason\n')
    f.write(''.join(x + '\n' for x in nondet))
with open(os.path.join(G, 'red_cases.txt'), 'w', encoding='utf-8') as f:
    f.write('\n'.join(red_lines) + ('\n' if red_lines else ''))
print(f'cases: {len(lines)} (accept {n_accept}, verify {n_verify}, parse {n_parse}; with binary {n_run}); red: {len(red_lines)}; nondet: {len(nondet)}')
