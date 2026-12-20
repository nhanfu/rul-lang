#!/bin/sh
# selfhost/tools/tier0x/gen.sh TOOL: build selfhost/tools/TOOL/TOOL.rul, a developer tool made from the
# Tier 0 interpreter (selfhost/tier0/[0-8]_*.rul, checked by check_tier0.sh). TOOL is autotune (trace
# is selfhost/tools/trace/trace.rux, written by hand from selfhost/tier0/tier0.rux; this script refuses it).
#   trace:    (retired) `rul trace`: the run, then the trace table (trace_tail.rul)
#   autotune: `rul autotune` in Rul: the Tier 0 baseline and the Rust error of structured programs, then
#             NOT PORTED for the columnar Tier 2 part (autotune_tail.rul)
# Both share the changes below: setv records each node's value in region 14 (for the trace table),
# the run reports its errors with the Rust messages (trace_early.rul: tfail, texit, tfloop), and the
# data holds the opcode name table (opn.txt), the value and structured tables (valop.txt, structs.txt).
# Re-run after changing selfhost/tier0 or these files: sh selfhost/tools/tier0x/gen.sh trace
set -eu
D=$(cd "$(dirname "$0")" && pwd)
T=$(cd "$D/../../tier0" && pwd)
TOOL=${1:?usage: gen.sh trace|autotune}
case $TOOL in
  trace) echo "gen.sh: trace is written in Rux (selfhost/tools/trace/trace.rux); it is not generated"; exit 2 ;;
  autotune) ;;
  *) echo "gen.sh: unknown tool $TOOL"; exit 2 ;;
esac
OUTDIR=$(cd "$D/.." && pwd)/$TOOL
OUT=$OUTDIR/$TOOL.rul
[ -d "$OUTDIR" ] || { echo "gen.sh: no directory $OUTDIR"; exit 2; }
W=$(mktemp)
trap 'rm -f "$W" "$W.src"' EXIT
# the parts: Tier 0 0-2, the trace error machinery, Tier 0 3-8, the table and tool functions
cat "$T"/[0-2]_*.rul "$D/trace_early.rul" "$T"/[3-8]_*.rul "$D/trace_tail.rul" "$D/autotune_tail.rul" > "$W.src"
python3 - "$W.src" "$D" "$T/9_entry.rul" "$OUT" "$TOOL" <<'PY'
import re, sys
src_path, D, entry_path, out_path, tool = sys.argv[1:6]
s = open(src_path).read()
opn = open(D + "/opn.txt").read().rstrip("\n")
valop = open(D + "/valop.txt").read().rstrip("\n")
structs = open(D + "/structs.txt").read().rstrip("\n")
entry = open(entry_path).read()

def once(text, old, new):
    assert text.count(old) == 1, ("expected one match", old[:60], text.count(old))
    return text.replace(old, new)

# 1. region 14 declaration (proof 15) after proof 14 (Tier 0 uses regions 0 .. 13)
s = once(s, "proof 14 rule=region_decl target=13 lo=0 hi=1048576 witness=u8:plain\n",
         "proof 14 rule=region_decl target=13 lo=0 hi=1048576 witness=u8:plain\n"
         "proof 15 rule=region_decl target=14 lo=0 hi=16777216 witness=i64:plain\n")

# 2. strings and tables (data seg 0)
strings = [
    ("K_D4", ".0000"), ("K_D3", ".000"), ("K_YES", "yes   "),
    ("K_KI64", "ScalarI64   "), ("K_KMASK", "ScalarMask  "), ("K_KU8", "ScalarU8    "),
    ("K_KUNU", "Unused      "), ("K_EMPTYS", "[]"),
    ("K_T1", "=== RUL (.rl) WHITE-BOX EXECUTION TRACE ("), ("K_T2", " SSA Nodes) ===\\n"),
    ("K_T3", "NODE   OPCODE          LIVE  KIND             LEN          MIN          MAX      SUM/TRUES NAN/INF  SAMPLE[0..4]\\n"),
    ("K_TFAIL", "Error: invalid operand state at node #"),
    ("K_TF_DIV", "integer division or remainder error at node #"),
    ("K_TF_STATE", "invalid operand state at node #"),
    ("K_TF_BND1", "region bounds out of range at node #"),
    ("K_TF_BND2", " (slot #"),
    ("K_TF_BND3", "): index="),
    ("K_TF_BND4", ", len="),
    ("K_TF_LOOP1", "loop bound exceeded at Loop node #"),
    ("K_TF_LOOP2", ": back-edge limit "),
    ("K_TF_LOOP3", " exhausted"),
    ("K_AS", "Error: structured control flow and typed scalar locals are unsupported in columnar Tier 1 / Tier 2"),
    ("K_NP", "NOT PORTED: this " + tool + " needs a value or an error that the tool does not port (f64 value, |value| > 2^53, arena data, or an error outside the ported set)"),
]
block = "".join('  %s = "%s"\n' % (k, v) for k, v in strings) + opn + "\n" + valop + "\n" + structs + "\n"
s = once(s, '  K_MAG = "9223372036854775808"\n}', '  K_MAG = "9223372036854775808"\n' + block + "}")

# 3. setv records the value of node j: word 2j = 1 (executed), word 2j+1 = the value
s = once(s, "RegionStore i64x1 4 $ix %3\nEnd 0\n",
         "RegionStore i64x1 4 $ix %3\n"
         "$tf = Mul %2 2\n"
         "$tv = Add $tf 1\n"
         "RegionStore i64x1 14 $tf 1\n"
         "RegionStore i64x1 14 $tv %3\n"
         "End 0\n")

# 3a. globals of the error context: G_CURPC (node being run), G_BOK/G_BSLOT/G_BIDX/G_BLEN (region
# access), G_LOOPN/G_LOOPL (loop bound)
# (words 40.., after the last Tier 0 global G_SPOS = 25)
s = once(s, "const G_SPOS = 25\n",
         "const G_SPOS = 25\nconst G_CURPC = 40\nconst G_BOK = 41\nconst G_BSLOT = 42\n"
         "const G_BIDX = 43\nconst G_BLEN = 44\nconst G_LOOPN = 45\nconst G_LOOPL = 46\n")
# the region access checks record their slot, index and length (rload and rstore)
assert s.count("$len = Call tr::dget(%0, 1)\n$neg = CmpLt %1 0\n") == 2
s = s.replace("$len = Call tr::dget(%0, 1)\n$neg = CmpLt %1 0\n",
              "$len = Call tr::dget(%0, 1)\nRegionStore i64x1 2 G_BOK 1\nRegionStore i64x1 2 G_BSLOT %0\n"
              "RegionStore i64x1 2 G_BIDX %1\nRegionStore i64x1 2 G_BLEN $len\n$neg = CmpLt %1 0\n")
# the loop bound: the Loop node and its bound (brto)
s = once(s, "_ = Call tr::fail(ERR_LOOP)\n",
         "$tlpz = Call tr::npidx(%3)\n$tlimz = Call tr::bound(%2, $tlpz)\n_ = Call tr::tfloop(%3, $tlimz)\n")
# every node: the node being run, and the per-node error state reset
s = once(s, "%dr = 0\n%op = Call tr::nop(%pc)\n",
         "%dr = 0\n%op = Call tr::nop(%pc)\nRegionStore i64x1 2 G_CURPC %pc\nRegionStore i64x1 2 G_BOK 0\n"
         "RegionStore i64x1 2 G_LOOPN -1\n")
# every other failure goes through tfail (the Rust messages)
assert s.count("Call tr::fail(") > 0
s = s.replace("Call tr::fail(", "Call tr::tfail(")

# 3b. a program's SysExit ends the run (texit in trace_early.rul: the Rust error with functions)
s = once(s, "_ = Call tr::exitp($xc)\n", "_ = Call tr::texit()\n  %done = 1\n")

# 4. every function may use region 14
s = s.replace("slots=0..=13", "slots=0..=14")

# 5. the entry point: the Tier 0 reading code, region 14 sized from the node count, then the tool's tail
head, sep, _ = entry.partition("_ = Call tr::run()\n")
assert sep, "entry marker"
head = head.replace("slots=0..=13", "slots=0..=14")
head = once(head, "_ = Call tr::scan()\n",
            "$t12a = Mul $nn 2\n"
            "$t12 = Add $t12a 2\n"
            "_ = RegionGrow 14 $t12\n"
            "_ = Call tr::scan()\n")
if tool == "trace":
    tail = """$nab = CmpLt 0 $na
If $nab
  _ = Call tr::tnp()
End
_ = Call tr::run()
$nfn = RegionLoad i64x1 2 G_NFUNC
$hasfn = CmpLt 0 $nfn
If $hasfn
  _ = Call tr::tfunc($nn)
End
RegionStore i64x1 2 G_OLEN 0
$okp = Call tr::tcheck($nn)
$badp = CmpEq $okp 0
If $badp
  _ = Call tr::tdall($nn)
End
_ = Call tr::tprint($nn)
_ = Call tr::oflush()
SysExit 0
End 0
output $entry
"""
else:
    tail = """$nab = CmpLt 0 $na
If $nab
  _ = Call tr::tnp()
End
_ = Call tr::run()
RegionStore i64x1 2 G_OLEN 0
$stc = Call tr::tstruct()
$stm = CmpEq $stc 1
If $stm
  _ = Call tr::tstructerr()
End
_ = Call tr::tnp()
SysExit 2
End 0
output $entry
"""
s = s.rstrip("\n") + "\n" + "\n# ---------------------------------------------------------------- entry\n" + head + tail

# 6. export ids follow the order of the Func definitions (as selfhost/tier0/gen.sh does)
order = re.findall(r'^(?:\$\w+ = )?Func (tr::\w+)', s, re.M)
ids = {n: i for i, n in enumerate(order)}
s = re.sub(r'^export func (tr::\w+) \d+$', lambda m: 'export func %s %d' % (m.group(1), ids[m.group(1)]), s, flags=re.M)
open(out_path, "w").write(s)
PY
echo "gen.sh: wrote $OUT"
