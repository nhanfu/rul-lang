#!/bin/sh
# selfhost/check_rux_check.sh: false positives of `rux --check`. For every .rul of the corpus that asm and vfy accept, the
# program converted by rul2rux must pass `rux` (which checks) too; a rejection is a false positive of the check.
# Prints accepted=<programs vfy accepts> rejected=<false positives>.
R=$(cd "$(dirname "$0")/.." && pwd)
B=$R/selfhost/build
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
cd "$R" || exit 1
acc=0; rej=0
for f in $(find selfhost examples stdlib bench -name '*.rul' -not -path 'selfhost/build/*' | sort); do
  "$B/asm" < "$f" > "$W/a.rl" 2> /dev/null || continue
  "$B/vfy" < "$W/a.rl" > /dev/null 2>&1 || continue
  acc=$((acc+1))
  "$B/rul2rux" < "$f" > "$W/x.rux" 2> /dev/null || { echo "FAIL $f: rul2rux failed"; rej=$((rej+1)); continue; }
  if ! "$B/rux" "$f" < "$W/x.rux" > "$W/x.rul" 2> "$W/err"; then echo "FALSE POSITIVE $f: $(head -n 1 "$W/err")"; rej=$((rej+1)); fi
done
echo "rux check: accepted_by_vfy=$acc rejected_by_rux=$rej"
[ $rej -eq 0 ]
