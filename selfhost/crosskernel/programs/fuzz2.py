import random,sys,os,collections
from concurrent.futures import ThreadPoolExecutor
sys.dont_write_bytecode=True; sys.path.insert(0,os.path.dirname(os.path.abspath(__file__))); import fuzz
def eqhead(r,V,b):
    v=r.choice(V); L=r.choice([3,7,8,'c','c']); x=r.random()
    if x<.3: return [f'break if {v} >= {L}']+b
    t=r.choice([f'{v} == {L}',f'{L} == {v}',f'!({v} != {L})',f'{v} == {L} || {r.choice(V)} > 9'])
    if r.random()<.7: b=[q for q in b if not q.strip().startswith(f'{v} ')]+[r.choice([f'{v} += 1',f'{v} = {v} + 1',f'{v} += 2'])]
    if x<.7: return [f'break if {t}']+b
    return [f'if {t} {{']+(['  '+f'{r.choice(V)} = {r.choice([0,3,7])}'] if r.random()<.3 else [])+['  '+r.choice(['break','break','continue','return 0']),'}']+b
def gen(seed):
    r=random.Random(seed); V=['i','k']; lab=[0]; L=[]
    lo=r.choice([-3,0,0,1,3,7]); hi=max(lo,r.choice([0,1,3,7,7,8,20]))
    val=lambda: r.choice([0,0,1,3,5,7,7,8,20,-3])
    def cond():
        v=r.choice(V+V+['c']); return r.choice([f'{v} {r.choice(["<","<=",">",">=","=="])} {val()}',f'0 <= {v} && {v} < {r.choice([4,8,9])}',f'!({v} < {val()})'])
    def jc(): return f'c {r.choice(["==","==",">","<"])} {r.randint(0,8)}' if r.random()<.65 else cond()
    def asg(): return r.choice([f'{r.choice(V)} = {val()}',f'{r.choice(V)} = {val()}',f'{r.choice(V)} += 1','k = i','i = id(c)'])
    def jump(ls):
        j=r.choice(['break','break','continue']); t=r.choice(ls) if r.random()<.4 else ''
        j=(j+' '+t).strip(); x=r.random()
        if x<.3: return [f'{j} if {jc()}']
        if x<.75: return [f'if {jc()} {{']+['  '+asg() for _ in range(r.randint(0,1))]+['  '+j,'}']
        return [f'if {jc()} {{','  '+j,'} else {','  '+asg(),'}']
    def usw(ls,d):
        o=[f'switch u[{r.choice(["c & 1","i & 1","0","1","2","k & 3"])}] {{']; ms=[('X',1),('Y',2),('Z',0)]; r.shuffle(ms)
        full=r.random()<.5
        for m,ar in ms if full else ms[:r.randint(1,2)]:
            ns=[r.choice([['p','q'],['i','q'],['p','k']])[z] for z in range(ar)]; 
            if len(set(ns))<ar: ns=['p','q'][:ar]
            body=jump(ls) if ls and r.random()<.35 else []
            free=[v for v in V if v not in ns]
            if not body and free and r.random()<.8: body=[f'{r.choice(free)} = {r.choice(ns+["0","7","5","20"])}']
            elif any(v in ns for v in V): body=[x for x in body if not any(x.strip().startswith(v+' ') for v in V)]
            o+=[f'  U.{m}{"("+", ".join(ns)+")" if ar else ""} => {{']+['    '+x for x in body]+['  }']
        if not full or r.random()<.3: o+=['  else => {']+['    '+x for x in (jump(ls) if ls and r.random()<.3 else [asg()])]+['  }']
        return o+['}']
    def sw(ls,d):
        if r.random()<.45: return usw(ls,d)
        s=r.choice(['c','c','i','k','c & 1','i & 1']); two='&' in s; o=[f'switch {s} {{']; b=0 if two else r.choice([0,0,1,5])
        en=not two and r.random()<.3; nq=2 if two or en else r.randint(1,3)
        for q in range(nq):
            o+=[f'  {"E2."+"ab"[q] if en else b+q} => {{']+['    '+x for x in (jump(ls) if ls and r.random()<.35 else [asg()] if r.random()<.8 else [])]+['  }']
        if (not two and not en) or r.random()<.3: o+=['  else => {']+['    '+x for x in (jump(ls) if ls and r.random()<.3 else [asg()] if r.random()<.6 else [])]+['  }']
        return o+['}']
    def loop(ls,d):
        lab[0]+=1; me=f"'l{lab[0]}"; ls=ls+[me]; b=[]
        for _ in range(r.randint(1,3)):
            x=r.random()
            b+= jump(ls) if x<.45 else [asg()] if x<.65 else sw(ls,d) if x<.82 else loop(ls,d-1) if d>0 else [f'if {cond()} {{','  '+asg(),'}']
        if r.random()<.6: b.append(f'{r.choice(V)} += 1')
        if r.random()<.45:
            inv=f' invariant {r.choice([0,0,-1])} <= {(w:=r.choice(V))} && {w} <= {r.choice([7,8,9])}' if r.random()<.35 else ''
            h=f'{me}: while {cond()} @bound(12){inv} {{'
        else:
            inv=f' invariant {r.choice([0,0,-1])} <= {(w:=r.choice(V))} && {w} <= {r.choice([7,8,9])}' if r.random()<.25 else ''
            h=f'{me}: loop @bound(12){inv} {{'
            if r.random()<.6: b=eqhead(r,V,b)
        q=r.random()
        if q<.25: b=[f'lease z{me[2:]} {{']+['  '+x for x in b]+['}']
        elif q<.4 and not b[-1].endswith('}'): b=b[:-1]+[f'lease z{me[2:]} {{','  '+b[-1],'}']
        o=[h]+['  '+x for x in b]+['}']
        if .4<q<.5: lab[0]+=1; o=[f'lease z{lab[0]} {{']+['  '+x for x in o]+['}']
        return o
    out=loop([],1) if r.random()<.75 else sw([],1)
    use=f'need({r.choice(V)})'
    if r.random()<.25: out=out+[f'if {cond()} {{','  return 0','}']+[use]
    elif r.random()<.7: out=out+[use]
    else:
        q=[n for n,x in enumerate(out) if x.endswith('{') and not x.strip().startswith('switch')]
        n=r.choice(q)+1; out=out[:n]+[' '*(len(out[n-1])-len(out[n-1].lstrip())+2)+use]+out[n:]
    return ('cap DIVERGE | STDIO\nenum E2 { a, b }\nenum U { X(i64), Y(i64, i64), Z }\nregion u: U slot 20 len 4\n'+''.join(f'region z{n}: u8 slot {n+3} len 4\n' for n in range(1,lab[0]+1))+'fn id(x: i64) -> i64 {\n  return x\n}\nfn need(x: i64) -> i64\nrequires '+f'{lo} <= x && x <= {hi}'+'\n{\n  return x\n}\nfn f(c: i64) -> i64 {\n'
      +f'  var i = {r.choice(["0","0","3","c","20"])}\n  var k = {r.choice(["0","1","7"])}\n  u[0] = U.{r.choice(["X(c)","Y(c, 3)","Z","X(7)"])}\n  u[1] = U.{r.choice(["X(8)","Y(i, c)","Z"])}\n'+r.choice(['','  if c < 0 || 8 < c {\n    return 0\n  }\n'])+'\n'.join('  '+x for x in out)+'\n  return 0\n}\nentry fn main() -> i64 {\n  if sys_argc() < 2 {\n'+''.join(f'    f(id({q}))\n' for q in range(-1,10))+'    return 0\n  }\n  f(id(sys_argc() - 3))\n  return 0\n}\n')
fuzz.gen=gen
if __name__=='__main__':
    a,b=int(sys.argv[1]),int(sys.argv[2])
    if b==0: print(gen(a)); sys.exit()
    C=collections.Counter(); O=collections.Counter(); bad=[]
    with ThreadPoolExecutor(int(os.environ.get('J','4'))) as ex:
        for k,seed,e in ex.map(fuzz.one,range(a,a+b)):
            C[k]+=1
            if k=='other': O[e.split(':',4)[-1][:90]]+=1
            if k=='UNSOUND': bad.append((seed,e))
    print(dict(C),bad[:4],O.most_common(4)); sys.exit(C['UNSOUND']>0)
