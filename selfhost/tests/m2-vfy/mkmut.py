# selfhost/tests/m2-vfy/mkmut.py: write edited copies of a .rl image for the table tests.
# Usage: python3 -I mkmut.py dump IMG            print proofs, const data and node count
#        python3 -I mkmut.py edit IMG DST SPEC   apply SPEC edits, rehash, write DST
# SPEC: comma-separated edits: p<k>.<field>=<v> (field rule|target|lo|hi|wit), c<off>=<byte>
# (const data byte at section offset off), n<k>.<field>=<v> (node field op|a|b|c|proof|tok),
# a<k>.<field>=<v> (arena descriptor field id|count|lane|mutable|version), with the graph hash recomputed so the image still loads.
import struct, sys
P = 0x100000001b3; B = 0xcbf29ce484222325; M = (1 << 64) - 1
def fnv(h, bs):
    for c in bs: h = ((h ^ c) * P) & M
    return h
def sections(b):
    na, np_, nn = struct.unpack_from('<III', b, 24)
    cdl, lkl, ffl, exl = struct.unpack_from('<IIII', b, 40)
    return na, np_, nn, cdl, lkl, ffl, exl
def rehash(b):
    na, np_, nn, cdl, lkl, ffl, exl = sections(b)
    cd = 64 + 16 * (na + np_ + nn)
    h = fnv(B, b[64:cd]); off = cd
    for tag, l in ((213, cdl), (214, lkl), (215, ffl), (216, exl)):
        if l: h = fnv(fnv(h, bytes([tag]) + struct.pack('<Q', l)), b[off:off + l])
        off += l
    struct.pack_into('<Q', b, 8, h)
def main():
    if sys.argv[1] == 'dump':
        b = bytearray(open(sys.argv[2], 'rb').read())
        na, np_, nn, cdl, lkl, ffl, exl = sections(b)
        print('arenas', na, 'proofs', np_, 'nodes', nn, 'cdl', cdl)
        for k in range(np_):
            o = 64 + 16 * na + 16 * k
            print('proof', k, 'rule', struct.unpack_from('<H', b, o)[0], 'target', struct.unpack_from('<H', b, o + 2)[0],
                  'lo', struct.unpack_from('<I', b, o + 4)[0], 'hi', struct.unpack_from('<I', b, o + 8)[0],
                  'wit', struct.unpack_from('<I', b, o + 12)[0])
        cd = 64 + 16 * (na + np_ + nn)
        print('const', b[cd:cd + cdl].hex())
        nb = 64 + 16 * (na + np_)
        for k in range(nn):
            o = nb + 16 * k
            print('node', k, 'op', hex(b[o]), 'lane', hex(b[o + 1]), 'proof', b[o + 3], 'in_a', struct.unpack_from('<I', b, o + 8)[0], 'in_b', struct.unpack_from('<I', b, o + 12)[0])
        return
    b = bytearray(open(sys.argv[2], 'rb').read())
    na, np_, nn, cdl, lkl, ffl, exl = sections(b)
    cd = 64 + 16 * (na + np_ + nn)
    for e in sys.argv[4].split(','):
        if e[0] == 'p':
            k, rest = e[1:].split('.', 1); f, v = rest.split('=')
            o = 64 + 16 * na + 16 * int(k)
            fmt = {'rule': ('<H', o), 'target': ('<H', o + 2), 'lo': ('<I', o + 4), 'hi': ('<I', o + 8), 'wit': ('<I', o + 12)}[f]
            struct.pack_into(fmt[0], b, fmt[1], int(v))
        elif e[0] == 'c':
            off, v = e[1:].split('=')
            b[cd + int(off)] = int(v)
        elif e[0] == 'n':
            k, rest = e[1:].split('.', 1); f, v = rest.split('=')
            o = 64 + 16 * (na + np_) + 16 * int(k)
            if f == 'proof': b[o + 3] = int(v)
            elif f == 'op': b[o] = int(v)
            elif f == 'a': struct.pack_into('<I', b, o + 8, int(v))
            elif f == 'b': struct.pack_into('<I', b, o + 12, int(v))
            elif f == 'tok': struct.pack_into('<I', b, o + 4, int(v))
            else: raise SystemExit('bad node field ' + f)
        elif e[0] == 'a':
            k, rest = e[1:].split('.', 1); f, v = rest.split('=')
            o = 64 + 16 * int(k)
            fmt = {'id': ('<I', o), 'count': ('<I', o + 4), 'lane': ('<B', o + 8), 'mutable': ('<B', o + 9),
                   'version': ('<I', o + 12)}[f]
            struct.pack_into(fmt[0], b, fmt[1], int(v))
        else:
            raise SystemExit('bad edit ' + e)
    rehash(b)
    open(sys.argv[3], 'wb').write(b)
main()
