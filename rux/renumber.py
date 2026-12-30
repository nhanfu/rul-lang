#!/usr/bin/env python3
"""Renumber `export func PREFIX::NAME ID` lines of a Rul source (x64.rul: cg::, vfy.rul: vf::) so ids follow the
order of the `Func PREFIX::NAME` definitions (the verifier wants dense ids declared in ascending order)."""
import re, sys
p = sys.argv[1] if len(sys.argv) > 1 else 'x64.rul'
s = open(p).read()
order = re.findall(r'^(?:\$\w+ = )?Func (\w+::\w+)', s, re.M)
ids = {n: i for i, n in enumerate(order)}
s = re.sub(r'^export func (\w+::\w+) \d+$', lambda m: 'export func %s %d' % (m.group(1), ids[m.group(1)]), s, flags=re.M)
open(p, 'w').write(s)
