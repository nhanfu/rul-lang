# selfhost/tools/decompile/gen.py: join the parts of the decompile tool into decompile.rul.
#
# Same shorthand as selfhost/cli/gen.py: `@"text"` stands for the operands `K_Sn.off, K_Sn.len` of a
# string in the constant data segment, `local %x = N` gets `%x = 0` after it, and every
# `Func dc::name  # (arity)` gets its export / func_sig / func_region_effect line. The name and
# layout tables (opcodes, lanes, proof rules, operand layouts of program_to_rul) are written here
# from the lists below, which follow src/bytecode.rs and src/transpiler.rs. The generated
# decompile.rul is checked in, so a bootstrap needs neither this script nor Python.
import glob, os, re

D = os.path.dirname(os.path.abspath(__file__))
parts = sorted(glob.glob(os.path.join(D, 'parts', '[1-9]_*.rul')))
body = ''.join(open(p).read() for p in parts)
body = re.sub(r'^(local (%[a-z0-9_]+) = [0-9]+)$', r'\1\n\2 = 0', body, flags=re.M)

OPS = ('1:ArenaInput 2:ConstF64 3:ArenaSlice 4:ArenaMutate 5:ConstI64 6:LocalGet 7:LocalSet '
       '8:ConstDataLen 9:ConstDataLoad 10:Add 11:Sub 12:Mul 13:Div 14:CmpGt 15:SelectZero 16:Min '
       '17:Max 18:CmpLt 19:CmpEq 1a:Abs 1b:Sqrt 1c:Floor 1d:Ceil 1e:Ln 1f:Exp 20:FilterCompact '
       '21:ReduceSum 22:ReduceMax 23:Gather 24:ReduceMin 25:MaskAnd 26:MaskOr 27:Fma 28:MaskNot '
       '29:Cast 2a:BitAnd 2b:BitOr 2c:BitXor 2d:Shl 2e:ShrU 2f:Rem 30:RingEnqueue 38:ShrS 39:CmpLtU '
       '40:AssertContract 50:Block 51:Loop 52:If 53:Else 54:End 55:Br 56:BrIf 57:Func 58:Return '
       '59:Call 5a:CallArg 5b:BrTable 5c:CallIndirect 60:RegionNew 61:RegionGrow 62:RegionLen '
       '63:RegionLoad 64:RegionStore 65:RegionFree 66:RegionLease 67:RegionEndLease 68:RegionMove '
       '69:RegionDrop 6a:RegionColumn 6b:RegionColumnStore 70:SysArgc 71:SysArgv 72:SysOpenAt '
       '73:SysRead 74:SysWrite 75:SysClose 76:SysStat 77:SysClockGettime 78:SysExit 79:SysSocket '
       '7a:SysSetsockopt 7b:SysBind 7c:SysListen 7d:SysAccept 7e:SysConnect 7f:SysGetsockname '
       '80:SysSendTo 81:SysRecvFrom 82:SysEpollCreate 83:SysEpollCtl 84:SysEpollWait 85:ChanSend '
       '86:ChanTrySend 87:ChanRecv 88:ChanTryRecv 89:ChanRecvVal 8a:ChanClose 8b:SysEventfd '
       '8c:ChanBindEventfd 8d:TaskSpawn 8e:TaskJoin 8f:TaskSelf 90:SysCpuCount 91:FfiBuf 92:FfiCall')
OPS = [(int(v, 16), n) for v, n in (t.split(':') for t in OPS.split())]
OPV = {n: v for v, n in OPS}

# operand layout class of each opcode in program_to_rul (the branches of its node loop, in order;
# an opcode takes the first branch that lists it, 0 = the default `a=ref b=ref`)
LAYOUT = [
    (1, 'ConstF64'), (2, 'ConstI64'), (3, 'Fma'), (4, 'RegionStore'), (5, 'RegionColumn'),
    (6, 'RegionColumnStore'), (7, 'Call TaskSpawn'), (8, 'CallIndirect'), (9, 'CallArg'),
    (10, 'FfiBuf'), (11, 'FfiCall'),
    (12, 'SysArgv SysRead SysWrite SysBind SysConnect SysGetsockname SysSendTo SysRecvFrom'),
    (13, 'SysSocket SysSetsockopt SysEpollCtl'), (14, 'SysAccept'), (15, 'SysEpollWait'),
    (16, 'SysStat'), (17, 'Return'),
    (18, 'ArenaInput ArenaMutate LocalSet ConstDataLoad RegionNew RegionGrow RegionLoad ChanBindEventfd'),
    (19, 'ChanSend ChanTrySend'),
    (20, 'LocalGet ConstDataLen Block Loop Br RegionLen RegionFree RegionLease RegionEndLease '
         'RegionMove RegionDrop Func SysArgc ChanRecv ChanTryRecv ChanRecvVal ChanClose TaskSelf SysCpuCount'),
    (21, 'If BrIf BrTable SysOpenAt SysClose SysClockGettime SysExit SysEpollCreate TaskJoin'),
    (22, 'Else End'),
]
# format_node_ref: a non-`a` operand 0 of these opcodes prints as `0`
ZERO = ('ArenaInput ArenaSlice Abs Sqrt Floor Ceil Ln Exp ReduceSum ReduceMax ReduceMin MaskNot '
        'Cast RingEnqueue AssertContract').split()

def hexblob(b):
    return 'hex "%s"' % b.hex()

def names(size, entries, w=24):
    rec = [b'\0' * w] * size
    for value, name in entries:
        b = name.encode('ascii')
        assert len(b) < w, name
        rec[value] = bytes([len(b)]) + b + bytes(w - 1 - len(b))
    return hexblob(b''.join(rec))

tables = []
tables.append(('K_OPN', names(256, OPS)))
lay = bytearray(256)
for cls, ops in LAYOUT:
    for o in ops.split():
        if lay[OPV[o]] == 0:
            lay[OPV[o]] = cls
tables.append(('K_LAY', hexblob(bytes(lay))))
zr = bytearray(256)
for o in ZERO:
    zr[OPV[o]] = 1
tables.append(('K_ZR', hexblob(bytes(zr))))
lanes = []
for e, en in ((1, 'f64'), (2, 'i64'), (3, 'mask'), (5, 'u8')):
    for w in (1, 4, 8):
        lanes.append(((e << 4) | w, '%sx%d' % (en, w)))
tables.append(('K_LANEN', names(256, lanes, 8)))
tables.append(('K_POLN', names(4, [(0, 'l1'), (1, 'simd'), (2, 'multicore'), (3, 'gpudma')], 16)))
tables.append(('K_RULEN', names(16, [(1, 'slice_bounds'), (2, 'gather_bounds'), (3, 'block_sig'),
    (4, 'loop_bound'), (5, 'func_sig'), (6, 'region_decl'), (7, 'region_index_in_bounds'),
    (8, 'func_region_effect'), (9, 'const_data_seg'), (10, 'const_data_in_bounds'),
    (11, 'br_table_spec'), (12, 'call_table'), (13, 'chan_decl'), (14, 'func_proof_base')])))
tables.append(('K_ELEMS', names(8, [(1, 'f64'), (2, 'i64'), (3, 'bool'), (5, 'u8')], 8)))
tables.append(('K_ELEMC', names(8, [(1, 'f64'), (2, 'i64'), (3, 'mask'), (5, 'u8')], 8)))
tables.append(('K_ROLEN', names(4, [(0, 'plain'), (1, 'input'), (2, 'output')], 8)))
tables.append(('K_STATEN', names(4, [(0, 'owned'), (1, 'leased'), (2, 'moved')], 8)))
tables.append(('K_FFIPN', names(8, [(0, 'i64'), (1, 'f64'), (2, 'ptr_ro'), (3, 'ptr_nul'), (4, 'ptr_mut')], 8)))
tables.append(('K_FFIRN', names(4, [(0, 'void'), (1, 'i64'), (2, 'f64')], 8)))
tables.append(('K_FBMN', names(4, [(0, 'ptr_ro'), (1, 'ptr_nul'), (2, 'ptr_mut')], 8)))
tables.append(('K_LINKD', names(2, [(0, 'export'), (1, 'import')], 8)))
tables.append(('K_LINKK', names(4, [(0, 'func'), (1, 'region'), (2, 'chan')], 8)))
tables.append(('K_HEX', '"0123456789abcdef"'))

# --compact (program_to_compact_rul): class of each opcode in count_frame_ssa_uses (K_CUSE),
# plan_compact_expr_node (K_CPLAN) and write_compact_canonical_fallback (K_CCAN); an opcode
# takes the first class that lists it, 0 = the default two-operand branch. K_CFOLD = 1 for the
# opcodes is_foldable_into_local_set rejects.
SYSV = 'SysArgv SysRead SysWrite SysBind SysConnect SysGetsockname SysSendTo SysRecvFrom'
UNARY = ('ArenaSlice Abs Sqrt Floor Ceil Ln Exp ReduceSum ReduceMax ReduceMin MaskNot Cast '
         'RingEnqueue AssertContract If BrIf BrTable SysOpenAt SysClose SysClockGettime SysExit '
         'SysEpollCreate TaskJoin')
RAW = ('ArenaInput LocalGet ConstDataLen Block Loop Br RegionLen RegionFree RegionLease '
       'RegionEndLease RegionMove RegionDrop Func SysArgc ChanRecv ChanTryRecv ChanRecvVal '
       'ChanClose TaskSelf SysCpuCount')
INB = 'ArenaMutate LocalSet ConstDataLoad RegionNew RegionGrow RegionLoad ChanBindEventfd'
CUSE = [(1, 'ConstF64 ConstI64 ' + RAW), (2, 'Fma'), (3, 'RegionStore'), (4, 'RegionColumn'),
        (5, 'RegionColumnStore'), (6, 'Call TaskSpawn'), (7, 'CallIndirect'), (8, 'CallArg'),
        (9, 'FfiBuf'), (10, 'FfiCall'), (11, SYSV), (12, 'SysSocket SysSetsockopt SysEpollCtl'),
        (13, 'SysAccept'), (14, 'SysEpollWait'), (15, 'SysStat'), (16, 'Return'), (17, INB),
        (18, 'ChanSend ChanTrySend'), (19, UNARY), (20, 'Else End')]
CPLAN = [(1, 'ConstF64'), (2, 'ConstI64'),
         (3, 'Block Loop SysArgc ChanRecvVal TaskSelf SysCpuCount'),
         (4, 'ArenaInput LocalGet ConstDataLen Br RegionLen RegionFree RegionLease RegionEndLease '
             'RegionDrop Func ChanClose'),
         (5, 'RegionMove'), (6, 'ChanRecv ChanTryRecv'), (7, 'Return'), (8, 'Else End'),
         (9, 'Call TaskSpawn'), (10, 'Fma'), (11, 'RegionStore'), (12, 'RegionColumn'),
         (13, 'RegionColumnStore'), (14, 'CallIndirect'), (15, 'FfiBuf'), (16, 'FfiCall'),
         (17, SYSV), (18, 'SysSocket SysSetsockopt SysEpollCtl'), (19, 'SysEpollWait'),
         (20, 'SysAccept'), (21, 'SysStat'), (22, 'CallArg'), (23, INB),
         (24, 'ChanSend ChanTrySend'), (25, 'BrIf BrTable SysOpenAt'), (26, UNARY)]
CCAN = [(1, 'ConstF64'), (2, 'ConstI64'), (3, 'Fma'), (4, 'RegionStore'), (5, 'RegionColumn'),
        (6, 'RegionColumnStore'), (7, 'Call TaskSpawn'), (8, 'CallIndirect'), (9, 'CallArg'),
        (10, 'FfiBuf'), (11, 'FfiCall'), (12, SYSV), (13, 'SysSocket SysSetsockopt SysEpollCtl'),
        (14, 'SysAccept'), (15, 'SysEpollWait'), (16, 'SysStat'), (17, 'Return'), (18, INB),
        (19, 'ChanSend ChanTrySend'), (20, RAW), (21, UNARY), (22, 'Else End')]
NOFOLD = ('Func Block Loop If Else End Br BrIf BrTable Return LocalSet RegionStore '
          'RegionColumnStore RegionFree RegionLease RegionEndLease RegionMove RegionDrop CallArg '
          'ArenaMutate RingEnqueue AssertContract SysExit ChanClose')

def classes(spec):
    t = bytearray(256)
    for cls, ops in spec:
        for o in ops.split():
            if t[OPV[o]] == 0:
                t[OPV[o]] = cls
    return hexblob(bytes(t))

tables.append(('K_CUSE', classes(CUSE)))
tables.append(('K_CPLAN', classes(CPLAN)))
tables.append(('K_CCAN', classes(CCAN)))
tables.append(('K_CFOLD', classes([(1, NOFOLD)])))
tables.append(('K_CFLAG', '"--compact"'))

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

data = ['  %s = %s' % (k, v) for k, v in tables]
for t, k in strs.items():
    data.append('  %s = "%s"' % (k, esc(t.encode('utf-8'))))

head = open(os.path.join(D, 'parts', '0_head.rul')).read()
nslots = int(re.search(r'^const NREGIONS = (\d+)$', head, re.M).group(1))
slots = ','.join(str(i) for i in range(nslots))
fns = []
for fid, m in enumerate(re.finditer(r'^(?:\$entry = )?Func (dc::\w+)(?:\s+#\s*\((\d+)\))?\s*$', body, re.M)):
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
open(os.path.join(D, 'decompile.rul'), 'w').write(out)
