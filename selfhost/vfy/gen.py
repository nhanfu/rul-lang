# selfhost/vfy/gen.py: join the parts of the Rul verifier into selfhost/vfy.rul.
#
# The parts are plain Rul plus one shorthand: `@"text"` stands for the two operands
# `K_Sn.off, K_Sn.len` of a string in the constant data segment. This script collects those
# strings, the named messages of msgs.txt and the opcode-valid table (from
# ../asm/opcodes.txt) into `data seg 0`, writes the function table (export / func_sig /
# func_region_effect for every `Func vf::name  # (arity)`, before the first function so calls
# may go forward), and adds `%x = 0` after every `local %x = N` (the verifier wants every
# local written on every path before a read). The generated vfy.rul is checked in, so a
# bootstrap needs neither this script nor Python.
import glob, os, re, sys

D = os.path.dirname(os.path.abspath(__file__))
parts = sorted(glob.glob(os.path.join(D, '[1-9]_*.rul')))
body = ''.join(open(p).read() for p in parts)
sys.path.insert(0, D)
from gen_dispatch import dispatch
body = body.replace('@dispatch\n', dispatch() + '\n')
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
def lit(m):
    t = m.group(1)
    if t not in strs:
        strs[t] = 'K_S%d' % len(strs)
    k = strs[t]
    return '%s.off, %s.len' % (k, k)
body = re.sub(r'@"([^"]*)"', lit, body)

data = []
for line in open(os.path.join(D, 'msgs.txt')).read().split('\n'):
    if not line:
        continue
    name, text = line.split('\t', 1)
    data.append('  K_%s = "%s"' % (name, esc(text.encode())))
for t, k in strs.items():
    data.append('  %s = "%s"' % (k, esc(t.encode())))
valid = bytearray(256)
for l in open(os.path.join(D, '..', 'asm', 'opcodes.txt')):
    if '=' in l:
        valid[int(l.split('=')[1].strip().rstrip(','), 16)] = 1
data.append('  K_OPV = "%s"' % esc(bytes(valid)))
# opcodes not allowed in a columnar kernel Func (verifier.rs check_active_func_frame: the matches! list
# plus the sys / chan / task / ffi classes); 61 opcodes
kfrb = bytearray(256)
for o in [0x01, 0x03, 0x04, 0x08, 0x09, 0x23, 0x30] + list(range(0x50, 0x54)) + [0x55, 0x56] \
        + list(range(0x59, 0x5D)) + [0x60, 0x61] + list(range(0x63, 0x6A)) + list(range(0x70, 0x93)):
    kfrb[o] = 1
data.append('  K_KFRB = "%s"' % esc(bytes(kfrb)))

fns = []
slots = ','.join(str(i) for i in range(21))  # 0..15, the FFI regions 16..18, argv 19, arena snapshots 20
for fid, m in enumerate(re.finditer(r'^(?:\$entry = )?Func (vf::\w+)(?:\s+#\s*\((\d+)\))?\s*$', body, re.M)):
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
open(os.path.join(D, '..', 'vfy.rul'), 'w').write(out)
