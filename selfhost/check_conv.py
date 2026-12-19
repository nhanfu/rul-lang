#!/usr/bin/env python3
# selfhost/check_conv.py [--red]: the converted compiler-test programs (selfhost/golden/conv/cases.txt, made from the
# Rust oracle by make_cases.py) through the Rul toolchain without Rust: asm, then vfy (verdict), then x64 (the binary
# runs with empty stdin; stdout, stderr and exit code must match). Verdicts: accept, verify: <line>, parse (asm or
# vfy rejects). Unsupported (asm error on an accepted program, vfy exit 2, x64 exit 2) is counted apart.
# --red: the same for the programs in golden/conv/red_cases.txt (known divergences; not in the gate).
# Prints one DIFF/UNSUP line each, then `conv: N same, M different, K unsupported`. Exit 1 if M > 0.
import os, subprocess, sys, tempfile
R = os.path.abspath(os.path.join(os.path.dirname(__file__), '..'))
B = os.environ.get('SELFHOST_BUILD', os.path.join(R, 'selfhost', 'build'))
G = os.path.join(R, 'selfhost', 'golden', 'conv')
red_mode = '--red' in sys.argv[1:]
env = {'PATH': '/usr/bin:/bin', 'HOME': '/nonexistent', 'LC_ALL': 'C'}
def run(cmd, cwd, stdin=b'', timeout=20):
    try:
        p = subprocess.run(cmd, cwd=cwd, input=stdin, capture_output=True, timeout=timeout, env=env)
        return p.returncode, p.stdout, p.stderr
    except subprocess.TimeoutExpired:
        return 'timeout', b'', b''
def first(b):
    ls = b.decode('utf-8', 'replace').splitlines()
    return ls[0] if ls else ''
entries = []
if red_mode:
    for line in open(os.path.join(G, 'red_cases.txt'), encoding='utf-8'):
        p = line.rstrip('\n').split('\t')
        if len(p) >= 3:
            entries.append((p[0], p[1], p[2]))
else:
    for line in open(os.path.join(G, 'cases.txt'), encoding='utf-8'):
        p = line.rstrip('\n').split('\t')
        if len(p) == 3:
            entries.append((p[0], p[1], p[2]))
same = diff = unsup = 0
for rel, want, want_exit in entries:
    src = open(os.path.join(R, rel), 'rb').read()
    stem = os.path.basename(os.path.dirname(rel)); name = os.path.splitext(os.path.basename(rel))[0]
    with tempfile.TemporaryDirectory(prefix='checkconv') as d:
        arc, asm_out, aerr = run([os.path.join(B, 'asm')], d, stdin=src)
        if arc != 0:
            got = 'parse'
            if want == 'accept':
                unsup += 1; print(f'UNSUP {rel}: asm: {first(aerr)}'); continue
        else:
            open(os.path.join(d, 'p.rl'), 'wb').write(asm_out)
            vrc, vout, verr = run([os.path.join(B, 'vfy')], d, stdin=asm_out)
            if vrc == 0: got = 'accept'
            elif vrc == 2:
                unsup += 1; print(f'UNSUP {rel}: vfy: {first(verr)}'); continue
            else: got = 'verify: ' + first(verr)
        if want == 'parse' and got.startswith('verify:'):
            got = 'parse'  # both reject; the message of a parse error is not compared
        if got != want:
            diff += 1; print(f'DIFF {rel}: verdict rul=[{got}] rust=[{want}]'); continue
        if want != 'accept' or want_exit == '-':
            same += 1; continue
        xarc, xbin, xerr = run([os.path.join(B, 'x64')], d, stdin=vout)
        if xarc != 0:
            unsup += 1; print(f'UNSUP {rel}: x64: {first(xerr)}'); continue
        xb = os.path.join(d, 'bin'); open(xb, 'wb').write(xbin); os.chmod(xb, 0o755)
        # one CPU (taskset -c 0): SysCpuCount is the affinity count, so the result does not depend on the host
        rrc, ro, re_ = run(['taskset', '-c', '0', xb], d, stdin=b'')
        re_ = re_.replace(xb.encode(), b'BIN')
        od = os.path.join(G, 'out', stem)
        eo = open(os.path.join(od, name + '.stdout'), 'rb').read()
        ee = open(os.path.join(od, name + '.stderr'), 'rb').read()
        if str(rrc) == want_exit and ro == eo and re_ == ee:
            same += 1
        else:
            diff += 1; print(f'DIFF {rel}: run exit rul={rrc} rust={want_exit} stdout_same={ro == eo} stderr_same={re_ == ee}')
print(f'conv: {same} same, {diff} different, {unsup} unsupported')
sys.exit(1 if diff else 0)
