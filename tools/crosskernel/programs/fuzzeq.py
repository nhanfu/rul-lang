import random,sys,os
sys.dont_write_bytecode=True; sys.path.insert(0,os.path.dirname(os.path.abspath(__file__))); import fuzz2,fuzz3
def gen(seed):
    r=random.Random(seed); g=r.choice(['','  if c < 0 || 8 < c {\n    return 0\n  }\n','  if c < 2 || 8 < c {\n    return 0\n  }\n'])
    st=r.choice(['0','0','1','2','3']); L=r.choice(['3','7','8','c','c','k'])
    t=r.choice([f'i == {L}',f'{L} == i',f'!(i != {L})',f'i == {L} || k > 9'])
    b=[f'break if {t}'] if r.random()<.6 else [f'if {t} {{']+r.choice([[],['  k = 3'],['  i = 0']])+['  '+r.choice(['break','break','continue','return 0']),'}']
    use='need(i)'
    body=[use] if r.random()<.6 else []
    x=r.random()
    if x<.12: body+=['k += 1']
    elif x<.24: body+=[f'if c == {r.randint(0,6)} {{','  '+r.choice(['i += 1','continue','k = 4','i = 0','break']),'}']
    elif x<.30: body+=['continue if k == 5']
    s=r.choice(['i += 1','i += 1','i = i + 1','i += 2','i = 1 + i'])
    body+=[s]
    if r.random()<.2: body+=[use]
    if r.random()<.1: body+=['i += 1'] 
    if r.random()<.1: b,body=[body[0]] if not body[0].endswith('{') else [],b+(body if body[0].endswith('{') else body[1:])
    after=[use] if use not in body else []
    inv=r.choice(['','','',' invariant 0 <= i',' invariant k <= 8'])
    o=[f'loop @bound(12){inv} {{']+['  '+q for q in b+body]+['}']+after
    return ('cap DIVERGE | STDIO\nfn id(x: i64) -> i64 {\n  return x\n}\nfn need(x: i64) -> i64\nrequires 0 <= x && x <= 7\n{\n  return x\n}\nfn f(c: i64) -> i64 {\n'
      +f'  var i = {st}\n  var k = {r.choice(["0","5","7"])}\n'+g+'\n'.join('  '+q for q in o)+'\n  return 0\n}\nentry fn main() -> i64 {\n  if sys_argc() < 2 {\n'+''.join(f'    f(id({q}))\n' for q in range(-1,10))+'    return 0\n  }\n  f(id(sys_argc() - 3))\n  return 0\n}\n')
fuzz2.gen=gen
if __name__=='__main__': fuzz3.main()
