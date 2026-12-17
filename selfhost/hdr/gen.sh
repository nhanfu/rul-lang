#!/bin/sh
# selfhost/hdr/gen.sh: join the parts of the C header tool into selfhost/hdr/hdr.rul: the header
# lines and the constant text (strings.rul), the function table for every `Func hdr::name` (regions
# 0..2 only), then the code. Like selfhost/asm/gen.sh, the output is checked in.
set -e
D=$(cd "$(dirname "$0")" && pwd)
B=$(mktemp)
trap 'rm -f "$B"' EXIT
n=$(grep -n '^# b8(i)' "$D/hdr_code.rul" | cut -d: -f1)
{
  head -n "$((n - 1))" "$D/hdr_code.rul"
  cat "$D/strings.rul"
  python3 - "$D/hdr_code.rul" <<'PY'
import re, sys
body = open(sys.argv[1]).read()
out, fid = [], 0
for m in re.finditer(r'^(?:\$entry = )?Func (hdr::\w+)(?:\s+#\s*\((\d+)\))?\s*$', body, re.M):
    name, ar = m.group(1), int(m.group(2) or 0)
    hi = '0' if ar == 0 else ','.join(['i64'] * ar)
    out.append(f'export func {name} {fid}')
    out.append(f'proof auto rule=func_sig target={name} lo={ar} hi={hi} witness=i64')
    out.append(f'func_region_effect func={name} slots=0,1,2 pre=owned post=owned')
    fid += 1
print('\n# ---------------------------------------------------------------- function table\n')
print('\n'.join(out))
PY
  tail -n +"$n" "$D/hdr_code.rul"
} > "$B"
mv "$B" "$D/hdr.rul"
trap - EXIT
