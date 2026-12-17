#!/bin/sh
# selfhost/tier0/gen.sh: join the parts of the Tier 0 interpreter into selfhost/tier0/tier0.rul
# and renumber its exported functions (ids follow the order of the Func definitions).
set -e
D=$(cd "$(dirname "$0")" && pwd)
cat "$D"/[0-9]_*.rul > "$D/tier0.rul"
python3 - "$D/tier0.rul" <<'PY'
import re, sys
p = sys.argv[1]
s = open(p).read()
order = re.findall(r'^(?:\$\w+ = )?Func (tr::\w+)', s, re.M)
ids = {n: i for i, n in enumerate(order)}
s = re.sub(r'^export func (tr::\w+) \d+$', lambda m: 'export func %s %d' % (m.group(1), ids[m.group(1)]), s, flags=re.M)
open(p, 'w').write(s)
PY
