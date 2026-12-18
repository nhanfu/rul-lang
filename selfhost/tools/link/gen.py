# selfhost/tools/link/gen.py: join the parts of the link tool into link.rul.
#
# Same shorthand as selfhost/tools/decompile/gen.py: `@"text"` stands for the operands
# `K_Sn.off, K_Sn.len` of a string in the constant data segment, `local %x = N` gets `%x = 0` after
# it, and every `Func lk::name  # (arity)` gets its export / func_sig / func_region_effect line.
# K_OPC (relocation class of each opcode, the arms of the body loop of link_modules_core in
# src/linker.rs) is written here. The generated link.rul is checked in.
import glob, os, re

D = os.path.dirname(os.path.abspath(__file__))
parts = sorted(glob.glob(os.path.join(D, 'parts', '[1-9]_*.rul')))
body = ''.join(open(p).read() for p in parts)
body = re.sub(r'^(local (%[a-z0-9_]+) = [0-9]+)$', r'\1\n\2 = 0', body, flags=re.M)

# relocation class per opcode value
OPC = {
    1: [0x57],                                            # Func: in_a = final func id
    2: [0x5A],                                            # CallArg (before SysSendTo / SysRecvFrom)
    3: [0x59, 0x8D],                                      # Call, TaskSpawn: in_a = func
    4: [0x5C],                                            # CallIndirect: table id in low 16
    5: [0x5B],                                            # BrTable: in_b = br table id
    6: [0x08, 0x09],                                      # ConstDataLen / Load: in_a = seg
    7: [0x60, 0x61, 0x62, 0x63, 0x64, 0x65, 0x66, 0x67, 0x69, 0x6A],  # region ops: in_a = slot
    8: [0x6B],                                            # RegionColumnStore: slot in low 16
    9: [0x68],                                            # RegionMove: in_a, in_b slots
    10: [0x71, 0x73, 0x74, 0x7B, 0x7E, 0x7F, 0x80, 0x81, 0x84],  # Sys: slot in high 16 of in_a
    11: [0x7D],                                           # SysAccept: slot (or 0xFFFF) high 16
    12: [0x72],                                           # SysOpenAt: in_b = slot
    13: [0x76],                                           # SysStat
    14: [0x85, 0x86, 0x87, 0x88],                         # Chan send / recv
    15: [0x8A, 0x8C],                                     # ChanClose, ChanBindEventfd
    16: [0x91],                                           # FfiBuf
    17: [0x92],                                           # FfiCall
}
opc = bytearray(256)
for cls, ops in OPC.items():
    for o in ops:
        opc[o] = cls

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
    return re.sub(r'\\(.)', lambda m: {'n': '\n', 't': '\t'}.get(m.group(1), m.group(1)), t)

def lit(m):
    t = unesc(m.group(1))
    if t not in strs:
        strs[t] = 'K_S%d' % len(strs)
    k = strs[t]
    return '%s.off, %s.len' % (k, k)
body = re.sub(r'@"((?:[^"\\]|\\.)*)"', lit, body)

data = ['  K_OPC = hex "%s"' % bytes(opc).hex(), '  K_HEX = "0123456789abcdef"']
for t, k in strs.items():
    data.append('  %s = "%s"' % (k, esc(t.encode('utf-8'))))

head = open(os.path.join(D, 'parts', '0_head.rul')).read()
nslots = int(re.search(r'^const NREGIONS = (\d+)$', head, re.M).group(1))
slots = ','.join(str(i) for i in range(nslots))
fns = []
for fid, m in enumerate(re.finditer(r'^(?:\$entry = )?Func (lk::\w+)(?:\s+#\s*\((\d+)\))?\s*$', body, re.M)):
    name, ar = m.group(1), int(m.group(2) or 0)
    hi = '0' if ar == 0 else ','.join(['i64'] * ar)
    fns.append('export func %s %d' % (name, fid))
    fns.append('proof auto rule=func_sig target=%s lo=%d hi=%s witness=i64' % (name, ar, hi))
    fns.append('func_region_effect func=%s slots=%s pre=owned post=owned' % (name, slots))

out = head
out += '\n# ---------------------------------------------------------------- constant data\n\n'
out += 'data seg 0 {\n' + '\n'.join(data) + '\n}\n'
out += '\n# ---------------------------------------------------------------- function table\n\n'
out += '\n'.join(fns) + '\n\n' + body
open(os.path.join(D, 'link.rul'), 'w').write(out)
