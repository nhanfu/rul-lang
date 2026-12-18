#!/usr/bin/env python3
# selfhost/opt/gen.py: assembles opt.rul from parts/: 0_head.rul, the function declarations
# (export ids in definition order, func_sig proofs and footprints; arity from the `# arity N`
# comment of each `Func opt::NAME` line), then parts/1_data.rul (with the lines of 1_strings.rul
# inside its data block) and the rest in name order.
import glob
import os
import re
import sys

here = os.path.dirname(os.path.abspath(__file__))
parts_dir = os.environ.get("OPT_PARTS", os.path.join(here, "parts"))
parts = sorted(glob.glob(os.path.join(parts_dir, "*.rul")))
parts = [p for p in parts if os.path.basename(p) not in ("0_head.rul", "1_data.rul", "1_strings.rul")]
data = os.path.join(parts_dir, "1_data.rul")
strings = os.path.join(parts_dir, "1_strings.rul")
head = os.path.join(parts_dir, "0_head.rul")
texts = {p: open(p, encoding="utf-8").read() for p in parts + [data, head, strings]}
# the lint strings go inside the single data seg block (a second block would repeat seg 0)
extra = [l for l in texts[strings].splitlines() if l.strip() and not l.lstrip().startswith("#")]
dlines = texts[data].rstrip("\n").split("\n")
assert dlines[-1].strip() == "}", "1_data.rul must end with the closing brace of its data block"
texts[data] = "\n".join(dlines[:-1] + extra + [dlines[-1]]) + "\n"

funcs = []
for p in parts:
    for m in re.finditer(r"^\$?\w*\s*=?\s*Func (opt::\w+)\s*#\s*arity (\d+)", texts[p], re.M):
        funcs.append((m.group(1), int(m.group(2))))
names = [f[0] for f in funcs]
assert len(names) == len(set(names)), "duplicate function"

decl = []
for i, (name, arity) in enumerate(funcs):
    decl.append("export func %s %d" % (name, i))
decl.append("")
for name, arity in funcs:
    hi = "0" if arity == 0 else ",".join(["i64"] * arity)
    decl.append("proof auto rule=func_sig target=%s lo=%d hi=%s witness=i64" % (name, arity, hi))
decl.append("")
for name, arity in funcs:
    decl.append("func_region_effect func=%s slots=0..=7 pre=owned post=owned" % name)
decl.append("")

out = [texts[head], "\n".join(decl) + "\n", texts[data]]
out += [texts[p] for p in parts]
result = "\n".join(s.rstrip("\n") for s in out) + "\n"
dst = sys.argv[1] if len(sys.argv) > 1 else os.path.join(here, "opt.rul")
open(dst, "w", encoding="utf-8").write(result)
print("functions", len(funcs), "lines", result.count("\n"), "written", dst)
