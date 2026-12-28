# a64emu.py FILE: runs a Linux ELF of the AArch64 backend on another machine, for the tests of the trap lines: the scalar
# instructions that the backend writes and the system calls write, exit, mmap and mprotect. Anything else stops it with
# exit code 1 and a message; it is no replacement for a run on real hardware (rux/check_aarch64.sh).
import sys, struct
f=open(sys.argv[1],'rb').read(); M64=(1<<64)-1
mem={}
def wr(a,b):
    for i,c in enumerate(b): mem[a+i]=c
def rd(a,n): return bytes(mem.get(a+i,0) for i in range(n))
phoff=struct.unpack_from('<Q',f,32)[0]; n=struct.unpack_from('<H',f,56)[0]; entry=struct.unpack_from('<Q',f,24)[0]
segs=[]
for i in range(n):
    t,fl,off,va,_,fs,ms,_=struct.unpack_from('<IIQQQQQQ',f,phoff+56*i)
    if t==1: wr(va,f[off:off+fs]); segs.append((va,va+ms,fl))
x=[0]*32; sp=0x7fff0000; nzcv=0; pc=entry; wr(sp,struct.pack('<QQ',1,0))
def R(i): return 0 if i==31 else x[i]
def S(i,v):
    if i!=31: x[i]=v&M64
def RS(i): return sp if i==31 else x[i]
def WS(i,v):
    global sp
    if i==31: sp=v&M64
    else: x[i]=v&M64
def sx(v,b): return v-(1<<b) if v>>(b-1)&1 else v
def subs(a,b):
    r=(a-b)&M64; sa,sb,sr=a>>63,b>>63,r>>63
    return r,(sr<<3)|((r==0)<<2)|((a>=b)<<1)|int(sa!=sb and sr!=sa)
def cond(c):
    N,Z,C,V=nzcv>>3&1,nzcv>>2&1,nzcv>>1&1,nzcv&1
    r=[Z,C,N,V,C and not Z,N==V,(N==V) and not Z,1][c>>1]
    return bool(r)!=bool(c&1 and c!=15)
steps=0
while 1:
    steps+=1
    assert any(a<=pc<b and fl&1 for a,b,fl in segs),hex(pc)
    w=struct.unpack('<I',rd(pc,4))[0]; nx=pc+4; rd_=w&31; rn=w>>5&31; rm=w>>16&31; imm12=w>>10&0xfff
    if w==0xd4000001:
        nr=x[8]
        if nr==64: (sys.stdout if x[0]==1 else sys.stderr).buffer.write(rd(x[1],x[2])); x[0]=x[2]
        elif nr in(93,94):
            sys.stdout.flush(); sys.stderr.flush(); sys.exit(x[0]&255)
        elif nr==222: x[0]=0x10000000+steps*4096
        elif nr==226: x[0]=0
        else: sys.exit('syscall %d'%nr)
    elif w>>23&0x1ff==0x1a5: S(rd_,(w>>5&0xffff)<<16*(w>>21&3))
    elif w>>23&0x1ff==0x1e5: h=16*(w>>21&3); S(rd_,R(rd_)&~(0xffff<<h)|(w>>5&0xffff)<<h)
    elif w&0xffe0fc00==0xf8606800 or w&0xffe0fc00==0xf8206800:
        a=RS(rn)+R(rm)&M64
        if w>>22&1: S(rd_,struct.unpack('<Q',rd(a,8))[0])
        else: wr(a,struct.pack('<Q',R(rd_)))
    elif w>>22==0x3e5: S(rd_,struct.unpack('<Q',rd(RS(rn)+imm12*8,8))[0])
    elif w>>22==0x3e4: wr(RS(rn)+imm12*8,struct.pack('<Q',R(rd_)))
    elif w>>26==5 or w>>26==0x25:
        if w>>31: x[30]=nx
        nx=pc+sx(w&0x3ffffff,26)*4
    elif w>>24==0x54:
        if cond(w&15): nx=pc+sx(w>>5&0x7ffff,19)*4
    elif w>>24 in(0xb4,0xb5):
        if (R(rd_)==0)==(w>>24==0xb4): nx=pc+sx(w>>5&0x7ffff,19)*4
    elif w>>24&0x9f==0x10 : S(rd_,pc+sx((w>>5&0x7ffff)<<2|w>>29&3,21))
    elif w>>24==0xeb and not w>>21&1: r,nzcv=subs(R(rn),R(rm)<<(w>>10&63)&M64); S(rd_,r)
    elif w>>22==0x3c4: r,nzcv=subs(RS(rn),imm12); S(rd_,r)
    elif w&0xffe00c00 in(0x9a800000,0x9a800400): S(rd_,R(rn) if cond(w>>12&15) else R(rm)+(w>>10&1))
    elif w&0xffe0fc00==0x8b000000: S(rd_,R(rn)+R(rm))
    elif w&0xffe0fc00==0xcb000000: S(rd_,R(rn)-R(rm))
    elif w&0xffe00000 in(0x8b200000,0xcb200000): v=R(rm); WS(rd_,RS(rn)+(v if w>>30&1==0 else -v))
    elif w>>22==0x244: WS(rd_,RS(rn)+imm12)
    elif w>>22==0x344: WS(rd_,RS(rn)-imm12)
    elif w&0xffe0fc00==0xaa000000: S(rd_,R(rn)|R(rm))
    elif w&0xffe0fc00==0x9ac00c00:
        a,b=sx(R(rn),64),sx(R(rm),64); q=0 if b==0 else abs(a)//abs(b)*(1 if (a<0)==(b<0) else -1); S(rd_,q)
    elif w&0xffe08000==0x9b008000: S(rd_,R(w>>10&31)-R(rn)*R(rm))
    elif w&0xffe08000==0x9b000000: S(rd_,R(w>>10&31)+R(rn)*R(rm))
    elif w>>22 in(0x2a6,0x2a4,0x2a3,0x2a5) and w>>31:
        i7=sx(w>>15&127,7)*8; ld=w>>22&1; m=w>>23&3; b=RS(rn); a=b+(i7 if m!=1 else 0)
        if ld: S(rd_,struct.unpack('<Q',rd(a,8))[0]); S(w>>10&31,struct.unpack('<Q',rd(a+8,8))[0])
        else: wr(a,struct.pack('<QQ',R(rd_),R(w>>10&31)))
        if m!=2: WS(rn,b+i7)
    elif w==0xd65f03c0: nx=x[30]
    else: sys.exit('unknown %08x at %x after %d'%(w,pc,steps))
    pc=nx
