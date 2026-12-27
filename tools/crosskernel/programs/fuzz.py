import random,subprocess,sys,os,tempfile,collections
from concurrent.futures import ThreadPoolExecutor
BUILD=os.environ.get('BUILD',os.path.join(os.path.dirname(os.path.abspath(__file__)),'..','..','..','rux','build'))
B=os.path.abspath(BUILD)
def gen(seed):
    r=random.Random(seed); out=[]; cnt=[0]; nac=[0]; un=[0]
    V=['i','k','m']
    def c(): return r.choice([-1,0,0,1,3,7,8,8,8])
    def cond():
        v=r.choice(V+['c']); o=r.choice(['<','<=','>','>=','==','!=']); s=f'{v} {o} {c()}'
        x=r.random()
        if x<.12: return f'!({s})'
        if x<.25: return f'{s} && {r.choice(V)} < {c()}'
        if x<.33: return f'{s} || {r.choice(V)} >= {c()}'
        return s
    def access(ind):
        v=r.choice(V); nac[0]+=1
        x=r.random() if un[0]<2 else .9
        if x<.75: un[0]+=1
        if x<.35:
            a=r.choice([0,0,0,1,-1]); b=r.choice([7,7,8,3,9])
            out.append(f'{ind}need{r.randrange(4)}({v})')
        elif x<.6: out.append(f'{ind}tab[{v}] = {r.randrange(8)}')
        elif x<.75: out.append(f'{ind}{r.choice(V)} = tab[{v}]')
        else:
            out.append(f'{ind}if 0 <= {v} && {v} < 8 {{'); out.append(f'{ind}  tab[{v}] = {r.randrange(9)}')
            if r.random()<.5: out.append(f'{ind}  {r.choice(V)} = {v}')
            out.append(f'{ind}}}')
    def block(ind,d,loops,n=None):
        for _ in range(n or r.randint(1,3)): stmt(ind,d,loops)
    def stmt(ind,d,loops):
        x=r.random()
        if x<.2: out.append(f'{ind}{r.choice(V)} = {r.choice([0,1,3,5,7,7,12])}')
        elif x<.3: out.append(f'{ind}{r.choice(V)} += {r.choice([1,1,2])}')
        elif x<.34: out.append(f'{ind}{r.choice(V)} = {r.choice(V)}')
        elif x<.37: out.append(f'{ind}var {r.choice(V)} = {r.randrange(9)}') if r.random()<.4 else out.append(f'{ind}k = id(k)')
        elif x<.5:
            if nac[0]<5: access(ind)
        elif x<.64 and loops:
            j=r.choice(['break','break','continue']); l=r.choice(loops) if r.random()<.35 else ''
            cs=cond()
            if r.random()<.5: out.append(f'{ind}{j} {l+" " if l else ""}if {cs}')
            else:
                out.append(f'{ind}if {cs} {{'); 
                if r.random()<.5: stmt(ind+'  ',0,[])
                out.append(f'{ind}  {j} {l}'.rstrip()); out.append(f'{ind}}}')
        elif x<.74 and d>0:
            out.append(f'{ind}if {cond()} {{'); block(ind+'  ',d-1,loops)
            if r.random()<.4: out.append(f'{ind}}} else {{'); block(ind+'  ',d-1,loops)
            out.append(f'{ind}}}')
        elif x<.86 and d>0:
            sel=r.choice(V+['c','c & 3','k & 1']); n=r.choice([2,3,4]) if '&' not in sel else (4 if '3' in sel else 2)
            base=0 if '&' in sel else r.choice([0,0,1,3])
            out.append(f'{ind}switch {sel} {{')
            for q in range(n):
                out.append(f'{ind}  {base+q} => {{'); block(ind+'    ',d-1,loops,r.choice([1,1,2])); out.append(f'{ind}  }}')
            if '&' not in sel or r.random()<.3:
                if r.random()<.8:
                    out.append(f'{ind}  else => {{'); 
                    if r.random()<.7: block(ind+'    ',d-1,loops,1)
                    out.append(f'{ind}  }}')
            out.append(f'{ind}}}')
        elif d>0:
            cnt[0]+=1; l=f"'l{cnt[0]}"; v=r.choice(V)
            if r.random()<.5:
                inv=''
                if r.random()<.4: w=r.choice(V); inv=f' invariant {r.choice([0,0,-1])} <= {w} && {w} <= {r.choice([7,7,8,12])}'
                out.append(f'{ind}{l}: while {cond()} @bound(12){inv} {{')
            else:
                out.append(f'{ind}{l}: loop @bound(12) {{')
                if r.random()<.6: out.append(f'{ind}  break if {v} {r.choice([">=",">","=="])} {r.choice([7,8,8,3])}')
            block(ind+'  ',d-1,loops+[l],r.randint(1,4))
            if r.random()<.6: out.append(f'{ind}  {v} += 1')
            out.append(f'{ind}}}')
    block('  ',3,[],r.randint(2,4))
    if nac[0]==0 or r.random()<.5: access('  ')
    needs=[(0,7),(0,8),(-1,7),(1,7)]
    s='cap DIVERGE | STDIO\nregion tab: i64 slot 0 len 8\nfn id(x: i64) -> i64 {\n  return x\n}\n'
    for n,(a,b) in enumerate(needs): s+=f'fn need{n}(x: i64) -> i64\nrequires {a} <= x && x <= {b}\n{{\n  return x\n}}\n'
    s+='fn f(c: i64) -> i64 {\n  var i = 0\n  var k = 0\n  var m = 3\n'+'\n'.join(out)+'\n  return 0\n}\nentry fn main() -> i64 {\n  f(id(sys_argc() - 2))\n  return 0\n}\n'
    return s
def one(seed):
    s=gen(seed)
    with tempfile.TemporaryDirectory() as d:
        open(d+'/p.rux','w').write(s)
        p=subprocess.run([B+'/rulc','p.rux','p.exe'],cwd=d,capture_output=True,text=True)
        if p.returncode:
            e=next((l for l in p.stderr.split('\n') if l and 'warning:' not in l),'')
            return ('refused' if 'proof kernel refuses' in e or e.startswith('error') else 'other',seed,e)
        for a in range(0,12):
            try: x=subprocess.run([d+'/p.exe']+['x']*a,capture_output=True,timeout=5).returncode
            except subprocess.TimeoutExpired: return ('other',seed,'timeout')
            if x not in (0,70): return ('UNSOUND',seed,f'args {a} exit {x}')
            if a==0 and x==0 and '< 2 {' in s: break
        return ('proved',seed,'')
if __name__=='__main__':
    a,b=int(sys.argv[1]),int(sys.argv[2])
    if b==0: print(gen(a)); sys.exit()
    C=collections.Counter(); O=collections.Counter(); shown=0
    with ThreadPoolExecutor(os.cpu_count()) as ex:
        for k,seed,e in ex.map(one,range(a,a+b)):
            C[k]+=1
            if k=='other': O[e.split(':',4)[-1][:90]]+=1
            if k=='UNSOUND' and shown<8: shown+=1; print(k,seed,e)
    print(dict(C)); print(O.most_common(8)); sys.exit(C['UNSOUND']>0)
