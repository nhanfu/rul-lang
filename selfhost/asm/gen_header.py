import re,sys
body=sys.stdin.read()
out=[]
fid=0
slots=','.join(str(i) for i in range(17))
for m in re.finditer(r'^(?:\$entry = )?Func (as::\w+)(?:\s+#\s*\((\d+)\))?\s*$',body,re.M):
    name,ar=m.group(1),int(m.group(2) or 0)
    hi='0' if ar==0 else ','.join(['i64']*ar)
    out.append(f'export func {name} {fid}')
    out.append(f'proof auto rule=func_sig target={name} lo={ar} hi={hi} witness=i64')
    out.append(f'func_region_effect func={name} slots={slots} pre=owned post=owned')
    fid+=1
print('\n# ---------------------------------------------------------------- function table\n')
print('\n'.join(out))
