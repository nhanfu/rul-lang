# selfhost/cli/gen.py: join the parts of the `rul` driver into selfhost/cli.rul.
#
# Same shorthand as selfhost/vfy/gen.py: `@"text"` stands for the operands `K_Sn.off, K_Sn.len` of a
# string in the constant data segment, `local %x = N` gets `%x = 0` after it, and every
# `Func rl::name  # (arity)` gets its export / func_sig / func_region_effect line. Fixed texts that
# must match the Rust `rul` byte for byte (help, version, ...) are read from msgs.txt (`NAME<TAB>text`,
# with \n for a newline) and from the golden outputs in ../golden/cli/out (`NAME<TAB>@golden:<case>`);
# `NAME<TAB>@line:<path>` copies a whole data line from a file (the opcode name table K_OPN).
# The generated cli.rul is checked in, so a bootstrap needs neither this script nor Python.
import glob, os, re

D = os.path.dirname(os.path.abspath(__file__))
G = os.path.join(D, '..', 'golden', 'cli', 'out')
parts = sorted(glob.glob(os.path.join(D, '[1-9]_*.rul')))
body = ''.join(open(p).read() for p in parts)
body = re.sub(r'^(local (%[a-z0-9_]+) = [0-9]+)$', r'\1\n\2 = 0', body, flags=re.M)

def esc(bs):
    o = ''
    for c in bs:
        if 32 <= c < 127 and chr(c) not in '"\\':
            o += chr(c)
        else:
            o += '\\x%02x' % c
    return o

strs = {}
def unesc(t):
    def one(m):
        g = m.group(1)
        if len(g) == 3:
            return chr(int(g[1:], 16))
        return {'n': '\n', 't': '\t'}.get(g, g)
    return re.sub(r'\\(x[0-9a-fA-F]{2}|.)', one, t)

def lit(m):
    t = unesc(m.group(1))
    if t not in strs:
        strs[t] = 'K_S%d' % len(strs)
    k = strs[t]
    return '%s.off, %s.len' % (k, k)
body = re.sub(r'@"((?:[^"\\]|\\.)*)"', lit, body)

data = []
for line in open(os.path.join(D, 'msgs.txt'), encoding='utf-8').read().split('\n'):
    if not line or line.startswith('#'):
        continue
    name, text = line.split('\t', 1)
    if text.startswith('@line:'):
        # a whole data line from another generator (the opcode name table of selfhost/tools/tier0x)
        data.append(open(os.path.join(D, text[len('@line:'):])).read().rstrip('\n'))
        continue
    if text.startswith('@golden:'):
        b = open(os.path.join(G, text[len('@golden:'):]), 'rb').read()
    else:
        b = text.replace('\\n', '\n').replace('\\t', '\t').encode('utf-8')
    data.append('  K_%s = "%s"' % (name, esc(b)))
for t, k in strs.items():
    data.append('  %s = "%s"' % (k, esc(t.encode('utf-8'))))

fns = []
nslots = int(re.search(r'^const NREGIONS = (\d+)$', open(os.path.join(D, '0_head.rul')).read(), re.M).group(1))
slots = ','.join(str(i) for i in range(nslots))
for fid, m in enumerate(re.finditer(r'^(?:\$entry = )?Func (rl::\w+)(?:\s+#\s*\((\d+)\))?\s*$', body, re.M)):
    name, ar = m.group(1), int(m.group(2) or 0)
    hi = '0' if ar == 0 else ','.join(['i64'] * ar)
    fns.append('export func %s %d' % (name, fid))
    fns.append('proof auto rule=func_sig target=%s lo=%d hi=%s witness=i64' % (name, ar, hi))
    fns.append('func_region_effect func=%s slots=%s pre=owned post=owned' % (name, slots))

out = open(os.path.join(D, '0_head.rul')).read()
out += '\n# ---------------------------------------------------------------- constant data\n\n'
out += 'data seg 0 {\n' + '\n'.join(data) + '\n}\n'
out += '\n# ---------------------------------------------------------------- function table\n\n'
out += '\n'.join(fns) + '\n\n' + body
open(os.path.join(D, '..', 'cli.rul'), 'w').write(out)
