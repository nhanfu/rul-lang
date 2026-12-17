import re,sys
ops={}
for l in open(sys.argv[1]):
    n,v=l.split('='); ops[n.strip()]=int(v.strip().rstrip(','),16)
NS=dict(OP=7,LANE=8,RULE=9,CAP=10,POL=11,STATE=12,ELEM=13,KEY=14,DIR=15,PKEY=16,ROLE=17,RES=19,FFIMODE=20,LKIND=21,PFIRST=22)
W=[]
def add(ns,v,*names):
    for n in names: W.append((NS[ns],v,n))
for n,v in ops.items(): add('OP',v,n)
add('LANE',0x11,'f64x1','f64','scalar'); add('LANE',0x14,'f64x4'); add('LANE',0x18,'f64x8')
add('LANE',0x21,'i64x1','i64'); add('LANE',0x24,'i64x4'); add('LANE',0x28,'i64x8')
add('LANE',0x31,'maskx1','bool'); add('LANE',0x34,'maskx4'); add('LANE',0x38,'maskx8')
add('LANE',0x51,'u8x1','u8'); add('LANE',0x54,'u8x4'); add('LANE',0x58,'u8x8')
rules=[('slice_bounds','SliceBounds'),('gather_bounds','GatherIndexInBounds'),('block_sig','BlockSig'),('loop_bound','LoopBound'),('func_sig','FuncSig'),('region_decl','RegionDecl'),('region_index_in_bounds','RegionIndexInBounds'),('func_region_effect','FuncRegionEffect'),('const_data_seg','ConstDataSeg'),('const_data_in_bounds','ConstDataInBounds'),('br_table_spec','BrTableSpec'),('call_table','CallTable'),('chan_decl','ChanDecl'),('func_proof_base','FuncProofBase')]
for i,(a,b) in enumerate(rules): add('RULE',i+1,a,b,str(i+1))
caps=[('none',0),('net_ring',1),('storage_dma',2),('gpu_dispatch',4),('diverge',8),('fs_read',0x10),('fs_write',0x20),('net',0x40),('clock',0x80),('stdio',0x100),('task',0x200),('ffi',0x400)]
for n,v in caps: add('CAP',v,n,n.upper(),'CAP_'+n.upper())
add('POL',0,'l1','AutoL1Tile'); add('POL',1,'simd','SimdStream','scalar','Scalar'); add('POL',2,'multicore','MultiCore'); add('POL',3,'gpudma','GpuDma')
add('STATE',0,'owned','Owned'); add('STATE',1,'leased','Leased'); add('STATE',2,'moved','Moved')
add('ELEM',1,'f64','F64'); add('ELEM',2,'i64','I64'); add('ELEM',3,'bool','BoolMask','mask'); add('ELEM',5,'u8','U8')
for i,k in enumerate(['fg','pol','proof','tok','const','const_i64','a','b','c','d','table','idx']): add('KEY',i+1,k)
for i,k in enumerate(['const','record','default','local','cap','arena','data','const_data','link_meta','export','import','ffi_meta','ffi','export_meta','c_export','br_table','call_table','chan','proof','func_region_effect','node','output']): add('DIR',i+1,k)
add('PKEY',1,'rule'); add('PKEY',2,'target','func'); add('PKEY',3,'lo'); add('PKEY',4,'slot'); add('PKEY',5,'base'); add('PKEY',6,'slots'); add('PKEY',7,'hi','pre','len'); add('PKEY',8,'witness','post')
add('ROLE',0,'plain','Plain'); add('ROLE',1,'input','Input'); add('ROLE',2,'output','Output')
res="none None true false void owned Owned leased Leased moved Moved cap arena data const record proof node output export import ffi c_export chan br_table call_table const_data link_meta ffi_meta export_meta i64 I64 f64 F64 u8 U8 mask Mask bool Bool BoolMask plain Plain input Input Output scalar region ptr_ro ptr_nul ptr_mut".split()
add('RES',1,*res)
add('FFIMODE',0,'ptr_ro','PtrRo','ptrro'); add('FFIMODE',1,'ptr_nul','PtrNul','ptrnul'); add('FFIMODE',2,'ptr_mut','PtrMut','ptrmut')
add('LKIND',0,'func'); add('LKIND',1,'region'); add('LKIND',2,'chan')
add('PFIRST',8,'func_region_effect','FuncRegionEffect'); add('PFIRST',14,'func_proof_base','FuncProofBase')
b=bytearray()
for ns,v,n in W:
    b+=bytes([ns,v&255,v>>8,len(n)])+n.encode()
b+=bytes([0])
def esc(bs):
    o=''
    for c in bs:
        if 32<=c<127 and chr(c) not in '"\\': o+=chr(c)
        else: o+='\\x%02x'%c
    return o
# opcode info
cls={}
def C(c,*names):
    for n in names: cls[n]=c
C(1,'CallIndirect');C(2,'CallArg');C(3,'SysArgv','SysRead','SysWrite','SysBind','SysConnect','SysGetsockname','SysSendTo','SysRecvFrom')
C(4,'SysEpollWait');C(5,'SysSocket','SysSetsockopt','SysEpollCtl');C(6,'SysAccept');C(7,'SysStat');C(8,'FfiBuf');C(9,'FfiCall')
C(10,'RegionColumnStore');C(11,'Fma');C(12,'RegionStore');C(13,'RegionColumn');C(14,'Call','TaskSpawn');C(15,'Return');C(16,'Else','End')
C(17,'ChanSend','ChanTrySend');C(18,'LocalGet','LocalSet');C(19,'ConstDataLen','ConstDataLoad');C(20,'Func');C(21,'ArenaInput')
C(22,'Block','Loop','Br','RegionLen','RegionFree','RegionLease','RegionEndLease','RegionMove','RegionDrop','SysArgc','ChanRecv','ChanTryRecv','ChanRecvVal','ChanClose','TaskSelf','SysCpuCount')
C(23,'ArenaMutate','RegionNew','RegionGrow','RegionLoad','ChanBindEventfd')
C(24,'ArenaSlice','Abs','Sqrt','Floor','Ceil','Ln','Exp','ReduceSum','ReduceMax','ReduceMin','MaskNot','Cast','RingEnqueue','AssertContract')
C(25,'If','BrIf','BrTable','SysOpenAt','SysClose','SysClockGettime','SysExit','SysEpollCreate','TaskJoin')
C(26,'ConstF64');C(27,'ConstI64')
mp={}
def M(m,*names):
    for n in names: mp[n]=m
M(0,'Block','Loop','SysArgc','ChanRecvVal','TaskSelf','SysCpuCount')
M(1,'ConstF64','ConstI64','ArenaInput','LocalGet','ConstDataLen','Br','RegionLen','RegionFree','RegionLease','RegionEndLease','RegionDrop','Func','ChanClose','ArenaSlice','Abs','Sqrt','Floor','Ceil','Ln','Exp','ReduceSum','ReduceMax','ReduceMin','MaskNot','Cast','RingEnqueue','AssertContract','If','Return','SysClose','SysClockGettime','SysExit','SysEpollCreate','TaskJoin')
M(2,'Add','Sub','Mul','Div','Rem','Min','Max','CmpGt','CmpLt','CmpLtU','CmpEq','SelectZero','FilterCompact','Gather','MaskAnd','MaskOr','BitAnd','BitOr','BitXor','Shl','ShrU','ShrS','SysListen','SysEventfd','ArenaMutate','LocalSet','ConstDataLoad','RegionNew','RegionGrow','RegionLoad','RegionMove','RegionColumn','ChanSend','ChanTrySend','ChanRecv','ChanTryRecv','ChanBindEventfd','BrIf','BrTable','SysOpenAt','Else','End')
M(3,'Fma','RegionStore','RegionColumnStore','Call','TaskSpawn','SysSocket','SysSetsockopt','SysEpollCtl','SysEpollWait')
M(4,'CallIndirect','CallArg','FfiBuf','FfiCall','SysArgv','SysRead','SysWrite','SysBind','SysConnect','SysGetsockname','SysSendTo','SysRecvFrom','SysAccept','SysStat')
noc0=set('ConstF64 Block Loop Func Call TaskSpawn CallIndirect FfiCall ConstDataLen ConstDataLoad SysArgc SysCpuCount TaskSelf ChanRecvVal'.split())
info=bytearray(512)
for n,v in ops.items():
    assert n in mp, n
    info[2*v]=mp[n] | (16 if n in noc0 else 0)
    info[2*v+1]=cls.get(n,0)
    info[2*v] |= 32  # valid opcode marker
    if n in ('CmpGt','CmpLt','CmpLtU','CmpEq','MaskAnd','MaskOr','MaskNot'): info[2*v] |= 64
    if n=='ConstF64': info[2*v] |= 128
print('  K_WORDS = "%s"'%esc(b))
print('  K_OPINFO = "%s"'%esc(info))
