#!/usr/bin/env python3
# selfhost/issue/gen.py: join the parts in selfhost/issue/parts/ (in name order) into
# selfhost/issue/report_issue.rul. Each `Func rl::NAME` gets its `export func`, `func_sig` and
# `func_region_effect` lines from the comment line above it (`# NAME(a, b): ...`; the arity is the
# number of comma-separated names in the parentheses). The marker `#@FUNCS@` in 00_const.rul is
# replaced by those lines; the data segment (99_data.rul) comes last because the assembler
# numbers data proofs after the others. Edit the parts, not report_issue.rul.
import glob, os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
parts = sorted(glob.glob(os.path.join(HERE, 'parts', '*.rul')))
text = ''.join(open(p).read() for p in parts)
lines = text.split('\n')

funcs = []  # (name, arity)
for idx, line in enumerate(lines):
    m = re.match(r'^(?:\$\w+ = )?Func (rl::\w+)\s*$', line)
    if not m:
        continue
    name = m.group(1)
    short = name[len('rl::'):]
    # the comment line directly above the Func line
    c = None
    j = idx - 1
    while j >= 0 and lines[j].startswith('#'):
        c = re.match(r'^# ' + re.escape(short) + r'\(([^)]*)\)', lines[j])
        if c:
            break
        j -= 1
    if not c:
        sys.exit(f'gen.py: no "# {short}(...)" comment above Func {name}')
    args = [a for a in c.group(1).split(',') if a.strip()]
    funcs.append((name, len(args)))

names = [f[0] for f in funcs]
if len(set(names)) != len(names):
    sys.exit('gen.py: duplicate Func name')

out = []
for i, (name, arity) in enumerate(funcs):
    out.append(f'export func {name} {i}')
const = open(os.path.join(HERE, 'parts', '00_const.rul')).read()
nreg = len(re.findall(r'^proof \d+ rule=region_decl', const, re.M))
proof_no = nreg  # the region_decl proofs 1..nreg are in 00_const.rul
gen_proofs = []
for name, arity in funcs:
    proof_no += 1
    hi = ','.join(['i64'] * arity) if arity else '0'
    gen_proofs.append(f'proof {proof_no} rule=func_sig target={name} lo={arity} hi={hi} witness=i64')
for name, arity in funcs:
    out.append(f'func_region_effect func={name} slots=0..={nreg - 1} pre=owned post=owned')
gen = '\n'.join(out[:len(funcs)]) + '\n' + '\n'.join(gen_proofs) + '\n' + '\n'.join(out[len(funcs):]) + '\n'

if '#@FUNCS@' not in const:
    sys.exit('gen.py: marker #@FUNCS@ missing from 00_const.rul')
body = ''.join(open(p).read() for p in parts if not p.endswith(('00_const.rul', '99_data.rul')))
data = open(os.path.join(HERE, 'parts', '99_data.rul')).read()
result = const.replace('#@FUNCS@\n', gen + '\n' + data + '\n') + body
open(os.path.join(HERE, 'report_issue.rul'), 'w').write(result)
print(f'gen.py: {len(funcs)} functions')
