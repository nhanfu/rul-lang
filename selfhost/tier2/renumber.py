#!/usr/bin/env python3
"""Renumber `export func NAME ID` lines of selfhost/tier2/tier2.rul so the ids follow the order of
the `Func NAME` definitions (the verifier wants dense ids in ascending order). Same rule as
selfhost/renumber.py, for the tr:: (copied soft-float) and t2:: names."""
import re, sys
p = sys.argv[1] if len(sys.argv) > 1 else 'tier2.rul'
s = open(p).read()
order = re.findall(r'^(?:\$\w+ = )?Func ((?:tr|t2)::\w+)', s, re.M)
ids = {n: i for i, n in enumerate(order)}
s = re.sub(r'^export func ((?:tr|t2)::\w+) \d+$', lambda m: 'export func %s %d' % (m.group(1), ids[m.group(1)]), s, flags=re.M)
open(p, 'w').write(s)
