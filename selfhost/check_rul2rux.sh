#!/bin/sh
# selfhost/check_rul2rux.sh [FILE.rul...]: the rul2rux round trip on the .rul corpus (selfhost/**, examples, stdlib, bench).
# For every file that `asm` accepts: rul2rux < f | rux | asm must give the same `.rl` bytes as asm < f. Files that asm
# rejects are counted as skipped (the round trip of a rejected program is not defined). Prints the number of lines
# that became Rux declarations and the number left inside `asm { }` blocks (the progress bar of the converter).
R=$(cd "$(dirname "$0")/.." && pwd)
B=$R/selfhost/build
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
cd "$R" || exit 1
if [ $# -gt 0 ]; then files=$*; else files=$(find selfhost examples stdlib bench -name '*.rul' -not -path 'selfhost/build/*' | sort); fi
n=0; ok=0; bad=0; skip=0; conv=0; raw=0
for f in $files; do
  n=$((n+1))
  if ! "$B/asm" < "$f" > "$W/ref.rl" 2> /dev/null; then skip=$((skip+1)); continue; fi
  if ! "$B/rul2rux" --stats < "$f" > "$W/x.rux" 2> "$W/stats"; then echo "FAIL $f: rul2rux failed"; bad=$((bad+1)); continue; fi
  if ! "$B/rux" "$f" < "$W/x.rux" > "$W/x.rul" 2> "$W/err"; then echo "FAIL $f: rux: $(head -n 1 "$W/err")"; bad=$((bad+1)); continue; fi
  if ! "$B/asm" < "$W/x.rul" > "$W/got.rl" 2> "$W/err"; then echo "FAIL $f: asm: $(head -n 1 "$W/err")"; bad=$((bad+1)); continue; fi
  if cmp -s "$W/ref.rl" "$W/got.rl"; then ok=$((ok+1)); else echo "FAIL $f: .rl bytes differ"; bad=$((bad+1)); fi
  c=$(sed -n 's/^converted=\([0-9]*\) asm=.*/\1/p' "$W/stats"); a=$(sed -n 's/^converted=[0-9]* asm=\([0-9]*\)/\1/p' "$W/stats")
  conv=$((conv+${c:-0})); raw=$((raw+${a:-0}))
done
echo "rul2rux round trip: files=$n ok=$ok fail=$bad skipped=$skip converted_lines=$conv asm_lines=$raw"
[ $bad -eq 0 ]
