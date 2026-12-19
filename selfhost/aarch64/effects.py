import re, sys
# aarch64/effects.py FILE: recompute the func_region_effect lines of every exported function as the
# regions it touches directly plus those of its callees (transitively). Run by gen.sh.
p = sys.argv[1]
L = open(p).read().split('\n')
bodies = {}
cur = None
for ln in L:
    m = re.match(r'^(?:export func |Func )(cg::\w+)', ln)
    fm = re.match(r'^(?:\$\w+ = )?Func (cg::\w+)', ln)
    if fm:
        cur = fm.group(1); bodies[cur] = []; continue
    if cur is not None:
        bodies[cur].append(ln)
direct = {}; calls = {}
for n, b in bodies.items():
    t = '\n'.join(b)
    regs = set(int(x) for x in re.findall(r'Region(?:Load|Store)\s+\S+\s+(\d+)\b', t))
    regs |= set(int(x) for x in re.findall(r'Region(?:Len|Grow)\s+(\d+)\b', t))
    direct[n] = regs
    calls[n] = set(re.findall(r'Call (cg::\w+)', t))
memo = {}
def foot(n, stack=()):
    if n in memo: return memo[n]
    if n in stack or n not in bodies: return direct.get(n, set())
    s = set(direct[n])
    for c in calls[n]:
        s |= foot(c, stack + (n,))
    memo[n] = s
    return s
out = []
i = 0
while i < len(L):
    ln = L[i]
    m = re.match(r'^export func (cg::\w+) \d+$', ln)
    if m:
        name = m.group(1)
        out.append(ln); i += 1
        while i < len(L) and (L[i].startswith('proof ') or L[i].startswith('func_region_effect')):
            if not L[i].startswith('func_region_effect'):
                out.append(L[i])
            i += 1
        s = sorted(foot(name))
        if s:
            out.append('func_region_effect func=%s slots=%s pre=owned post=owned' % (name, ','.join(str(x) for x in s)))
        else:
            out.append('func_region_effect func=%s slot=none pre=owned post=owned' % name)
        continue
    out.append(ln); i += 1
open(p, 'w').write('\n'.join(out))
