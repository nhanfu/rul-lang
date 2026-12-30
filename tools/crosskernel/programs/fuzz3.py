import sys,os,re,struct,subprocess,tempfile,collections
from concurrent.futures import ThreadPoolExecutor
sys.dont_write_bytecode=True; sys.path.insert(0,os.path.dirname(os.path.abspath(__file__))); import fuzz2
BUILD=os.environ.get('BUILD',os.path.join(os.path.dirname(os.path.abspath(__file__)),'..','..','..','rux','build'))
B=CLEAN=os.path.abspath(BUILD)
def need(s,body): 
    return re.sub(r'fn need\(x: i64\) -> i64\nrequires [^\n]*\n\{\n  return x\n\}',body,s)
def proves(src):
    p=subprocess.run([B+'/rux','p.rux','--oblig-data'],input=src,capture_output=True,text=True)
    if p.returncode:
        return None
    return subprocess.run([B+'/oblig'],input=p.stdout,capture_output=True,text=True).returncode==0
def one(seed):
    s=fuzz2.gen(seed)
    with tempfile.TemporaryDirectory() as d:
        o=need(s,'arena ob: u8 slot 0 len 1\nfn need(x: i64) -> i64 {\n  ob[0] = u8((x + 64) & 255)\n  sys_write(1, ob, 0, 1)\n  return x\n}')
        def sh(c,i): return subprocess.run(c,input=i,capture_output=True)
        a=sh([CLEAN+'/rux','o.rux'],o.encode()); b=sh([CLEAN+'/asm'],a.stdout); v=sh([CLEAN+'/vfy'],b.stdout); x=sh([CLEAN+'/x64','--checks'],v.stdout)
        if x.returncode or not x.stdout: return ('other',seed,(a.stderr+b.stderr+v.stderr+x.stderr).decode()[-200:])
        open(d+'/e','wb').write(x.stdout); os.chmod(d+'/e',0o755)
        q=subprocess.run([d+'/e'],capture_output=True,timeout=5); out=q.stdout[:-8] if q.returncode==0 else q.stdout
        if q.returncode==70:
            for k in range(1,12):
                z=subprocess.run([d+'/e']+['x']*k,capture_output=True,timeout=5); out+=z.stdout[:-8] if z.returncode==0 else z.stdout
                if z.returncode==63: q=z
        if q.returncode==63: return ('UNSOUND' if proves(need(s,'fn need(x: i64) -> i64 {\n  return x\n}')) else 'trap63',seed,'the invariant fails at run time')
        if q.returncode not in (0,70): return ('other',seed,'exit %d'%q.returncode)
    vals=sorted({v-64 for v in out})
    if not vals: return ('never',seed,'')
    F='fn need(x: i64) -> i64\nrequires %s\n{\n  return x\n}'
    lo,hi=vals[0],vals[-1]
    for c in ['x < %d'%hi if hi>0 else 'x + %d < 0'%(-hi),'%d < x'%lo if lo>=0 else '0 < x + %d'%(-lo)]:
        if proves(need(s,F%c)): return ('UNSOUND',seed,'%s but values %s'%(c,vals[:12]))
    t=proves(need(s,F%('x <= %d'%hi))) and proves(need(s,F%('%d <= x'%lo if lo>=0 else '0 <= x + %d'%(-lo))))
    return ('tight' if t else 'refuses',seed,'')
def main():
    a,b=int(sys.argv[1]),int(sys.argv[2]); C=collections.Counter(); bad=[]; ot=[]
    with ThreadPoolExecutor(int(os.environ.get('J','4'))) as ex:
        for k,seed,e in ex.map(one,range(a,a+b)):
            C[k]+=1
            if k=='UNSOUND': bad.append((seed,e))
            if k=='other': ot.append((seed,e))
    print(dict(C),len(bad),bad[:2],ot[:2]); sys.exit(C['UNSOUND']>0)
if __name__=='__main__': main()
