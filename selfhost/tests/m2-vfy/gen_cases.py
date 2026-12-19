# selfhost/tests/m2-vfy/gen_cases.py: build the table mutants listed in cases.txt into mut/ and
# write expected.txt with the verdict of the Rust oracle (`rul check`, first error line, as in
# selfhost/golden/vfy/mutants.txt). Run with python3 -I; needs target/release/rul.
import os, subprocess, sys
D = os.path.dirname(os.path.abspath(__file__))
R = os.path.abspath(os.path.join(D, '..', '..'))
RUL = sys.argv[1] if len(sys.argv) > 1 else '/home/nhanjs/projects/rul-lang/target/release/rul'
GOLD = os.path.join(R, 'golden', 'asm', 'bench', 'rul50', 'ref')
os.makedirs(os.path.join(D, 'mut'), exist_ok=True)
out = []
for line in open(os.path.join(D, 'cases.txt')):
    if line.startswith('#') or not line.strip():
        continue
    name, img, spec = line.split()
    src = os.path.join(GOLD, img + '.rl')
    dst = os.path.join(D, 'mut', name + '.rl')
    if spec == '-':
        data = open(src, 'rb').read(); open(dst, 'wb').write(data)
    else:
        subprocess.check_call([sys.executable, '-I', os.path.join(D, 'mkmut.py'), 'edit', src, dst, spec])
    p = subprocess.run([RUL, 'check', dst], capture_output=True, text=True)
    text = (p.stdout + p.stderr).strip().split('\n')
    if p.returncode == 0:
        verdict = 'accept'
    else:
        first = [l for l in text if l.strip()][0]
        verdict = 'reject: ' + (first[len('Error: '):] if first.startswith('Error: ') else first)
    out.append('%s %s' % (os.path.join('mut', name + '.rl'), verdict))
open(os.path.join(D, 'expected.txt'), 'w').write('\n'.join(out) + '\n')
print('\n'.join(out))
