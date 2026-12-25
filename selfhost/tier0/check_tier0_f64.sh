#!/bin/sh
# selfhost/tier0/check_tier0_f64.sh: the Tier 0 interpreter's f64 support (tier0.rul, soft-float in
# integer arithmetic) against the stored Rust Tier 0 results (selfhost/golden/tier0-f64, made by
# selfhost/golden/tier0-f64/regen.sh). For every program in selfhost/tests/wp-tier0-f64 the image is
# assembled and verified with the bootstrap tools, run through the tier0 binary, and its stdout and
# exit code are compared. Needs only selfhost/build (run selfhost/bootstrap.sh first).
set -eu
S=$(cd "$(dirname "$0")/.." && pwd)
B=$S/build
G=$S/golden/tier0-f64
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
"$B/rulc" --allow-unverified "$S/tier0/tier0.rux" "$W/tier0"
same=0
diff=0
for p in "$S"/tests/wp-tier0-f64/*.rul; do
  [ -f "$p" ] || continue
  n=$(basename "$p" .rul)
  if [ ! -f "$G/$n.exit" ]; then
    echo "MISSING golden $n"; diff=$((diff + 1)); continue
  fi
  "$B/asm" < "$p" > "$W/p.rl" && "$B/vfy" < "$W/p.rl" > "$W/v.rl"
  set +e
  "$W/tier0" - < "$W/v.rl" > "$W/out" 2> "$W/err"
  e=$?
  set -e
  if cmp -s "$W/out" "$G/$n.out" && [ "$e" = "$(cat "$G/$n.exit")" ]; then
    same=$((same + 1))
  else
    diff=$((diff + 1))
    echo "DIFF $n: exit $e (want $(cat "$G/$n.exit"))"
  fi
done
echo "check_tier0_f64: $same same, $diff different"
[ "$diff" = 0 ]
