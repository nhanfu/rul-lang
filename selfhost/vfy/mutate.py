# selfhost/vfy/mutate.py SRC DST SEED: write a random single-field mutant of the .rl image SRC
# to DST (operand, type lane, proof index, opcode, node order, proof field, capability or
# output node), with the graph hash recomputed so the image still loads. Used by check_vfy.sh.
import sys, random, struct
P=0x100000001b3; B=0xcbf29ce484222325; M=(1<<64)-1
def fnv(h,bs):
    for c in bs: h=((h^c)*P)&M
    return h
def rehash(b):
    na,np,nn=struct.unpack_from('<III',b,24)
    cdl,lkl,ffl,exl=struct.unpack_from('<IIII',b,40)
    cd=64+16*(na+np+nn)
    h=fnv(B,b[64:cd]); off=cd
    for tag,l in ((213,cdl),(214,lkl),(215,ffl),(216,exl)):
        if l: h=fnv(h,bytes([tag])+struct.pack('<Q',l)+b[off:off+l])
        off+=l
    struct.pack_into('<Q',b,8,h)
src,dst,seed=sys.argv[1],sys.argv[2],int(sys.argv[3])
r=random.Random(seed)
b=bytearray(open(src,'rb').read())
na,np,nn=struct.unpack_from('<III',b,24)
nb=64+16*(na+np)
kind=r.randrange(8)
i=r.randrange(nn); o=nb+16*i
if kind==0:   # in_a nudge
    v=struct.unpack_from('<I',b,o+8)[0]; struct.pack_into('<I',b,o+8,max(0,v+r.choice([-2,-1,1,2,7,40]))&0xffffffff)
elif kind==1:
    v=struct.unpack_from('<I',b,o+12)[0]; struct.pack_into('<I',b,o+12,max(0,v+r.choice([-2,-1,1,2,7,0x10000]))&0xffffffff)
elif kind==2: # lane
    b[o+1]=r.choice([0x11,0x21,0x31,0x51,0x24,0x28])
elif kind==3: # proof idx
    b[o+3]=r.choice([0,1,2,3,b[o+3]+1,b[o+3]-1 if b[o+3] else 0])
elif kind==4: # opcode swap among a supported set
    b[o]=r.choice([0x02,0x05,0x06,0x07,0x08,0x09,0x10,0x11,0x13,0x14,0x16,0x18,0x19,0x25,0x28,0x29,0x2A,0x2C,0x2E,0x38,0x39,0x50,0x51,0x52,0x53,0x54,0x55,0x56,0x57,0x58,0x59,0x5A,0x60,0x61,0x62,0x63,0x64,0x65,0x66,0x67,0x68,0x69,0x70,0x71,0x73,0x74,0x78])
elif kind==5: # delete node by swapping with neighbour
    j=min(nn-1,i+1); oj=nb+16*j; b[o:o+16],b[oj:oj+16]=b[oj:oj+16],b[o:o+16]
elif kind==6 and np: # proof field
    k=r.randrange(np); po=64+16*na+16*k; f=r.choice([2,4,8,12])
    if f==2: struct.pack_into('<H',b,po+2,r.randrange(12))
    else:
        v=struct.unpack_from('<I',b,po+f)[0]; struct.pack_into('<I',b,po+f,max(0,v+r.choice([-1,1,3,-3,100]))&0xffffffff)
else: # cap / output
    if r.random()<0.5: struct.pack_into('<Q',b,16,r.choice([0,8,256,264,16,32]))
    else: struct.pack_into('<I',b,36,r.randrange(nn+2))
rehash(b)
open(dst,'wb').write(b)
