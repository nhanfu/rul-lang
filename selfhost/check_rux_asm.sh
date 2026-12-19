#!/bin/sh
# selfhost/check_rux_asm.sh: the raw Rul text left in the cut-over Rux sources may only shrink.
#
# Counts the lines inside `asm { ... }` blocks of each cut-over source and compares them with the
# allowance below. A count above its allowance fails (raw text grew, or a raw block was added to a
# file that had none); a count below it passes and says so, so the allowance can be lowered.
# Lowering an allowance is the record of a conversion: edit the table in the same commit.
# Reasons for the remaining raw lines: selfhost/design/rux-open-questions.md (decision 41).
R=$(cd "$(dirname "$0")/.." && pwd)
cd "$R/selfhost" || exit 1
# file allowed_raw_lines
allow() {
cat <<'TABLE'
vfy.rux 347
asm.rux 916
x64.rux 1895
cli.rux 1622
aarch64.rux 141
tier0/tier0.rux 352
tools/graph/graph.rux 165
rux.rux 652
TABLE
}
bad=0; total=0; allowed=0
while read -r f max; do
  [ -f "$f" ] || { echo "FAIL $f: missing"; bad=$((bad+1)); continue; }
  n=$(awk '/^asm \{/ { inb = 1; next } inb && /^\}/ { inb = 0; next } inb { n++ } END { print n + 0 }' "$f")
  total=$((total+n)); allowed=$((allowed+max))
  if [ "$n" -gt "$max" ]; then echo "FAIL $f: $n raw lines, allowed $max"; bad=$((bad+1))
  elif [ "$n" -lt "$max" ]; then echo "ok $f: $n raw lines (allowance $max can be lowered)"
  fi
done <<EOF
$(allow)
EOF
# every asm block must belong to a listed file
for f in $(cd "$R/selfhost" && grep -l '^asm {' $(find . -name '*.rux' -not -path './build/*' -not -path './archive/*' -not -path './tests/*' | sed 's|^\./||') 2>/dev/null); do
  allow | grep -q "^$f " || { echo "FAIL $f: has asm { } but is not in the allowlist"; bad=$((bad+1)); }
done
echo "rux asm: raw lines $total, allowed $allowed, fail=$bad"
[ "$bad" -eq 0 ]
