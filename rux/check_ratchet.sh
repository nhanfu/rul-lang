#!/bin/sh
# rux/check_ratchet.sh [BASE]: a limit in tools/docs/budget.tsv may only go down (learn-from-blood M). Every page of the
# table at BASE (default: where this branch left origin/develop) must still be listed, with a limit that is no higher.
# A new page may be added. A change that raises a limit on purpose says so in its commit, and BASE moves past it.
R=$(cd "$(dirname "$0")/.." && pwd)
T=tools/docs/budget.tsv
if [ $# -gt 0 ]; then
  base=$1
else
  base=$(git -C "$R" merge-base HEAD origin/develop 2> /dev/null) || { echo "check_ratchet: no base commit; give one: check_ratchet.sh BASE" >&2; exit 2; }
fi
old=$(mktemp)
trap 'rm -f "$old"' EXIT
git -C "$R" show "$base:$T" > "$old" || { echo "check_ratchet: no $T at $base" >&2; exit 2; }
awk -F '\t' '
  /^#/ || NF < 2 { next }
  FNR == NR { was[$1] = $2 + 0; next }
  { now[$1] = $2 + 0 }
  END {
    bad = 0; n = 0
    for (p in was) {
      n++
      if (!(p in now)) { print "FAIL " p ": no longer has a limit"; bad = 1 }
      else if (now[p] > was[p]) { print "FAIL " p ": the limit was raised from " was[p] " to " now[p]; bad = 1 }
    }
    if (!bad) print "ratchet: " n " limits, none raised"
    exit bad
  }' "$old" "$R/$T"
