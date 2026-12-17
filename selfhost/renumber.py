#!/usr/bin/env python3
"""Renumber `export func cg::NAME ID` lines of x64.rul so ids follow the order of the
`Func cg::NAME` definitions (the verifier wants dense ids declared in ascending order)."""
import re, sys
p = sys.argv[1] if len(sys.argv) > 1 else 'x64.rul'
s = open(p).read()
order = re.findall(r'^(?:\$\w+ = )?Func (cg::\w+)', s, re.M)
ids = {n: i for i, n in enumerate(order)}
s = re.sub(r'^export func (cg::\w+) \d+$', lambda m: 'export func %s %d' % (m.group(1), ids[m.group(1)]), s, flags=re.M)
open(p, 'w').write(s)
