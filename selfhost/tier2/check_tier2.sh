#!/bin/sh
# selfhost/tier2/check_tier2.sh: the Tier 2 columnar executor (selfhost/tier2/tier2.rul) against the
# stored Rust Tier 2 results (selfhost/golden/tier2/<name>.bits and .exit, from the oracle built with
# `rul run --tier2-bits`; see selfhost/golden/tier2/README.md). For every program in
# selfhost/golden/tier2/programs the image is assembled with the bootstrap assembler (not verified:
# the verifier has no arena support yet), run as `tier2 <arena file> < image`, and its stdout and
# exit code are compared. Needs only selfhost/build (run selfhost/bootstrap.sh first).
set -eu
S=$(cd "$(dirname "$0")/.." && pwd)
B=$S/build
G=$S/golden/tier2
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
"$B/rulc" "$S/tier2/tier2.rul" "$W/tier2"
same=0
diff=0
for p in "$G"/programs/*.rul; do
  [ -f "$p" ] || continue
  n=$(basename "$p" .rul)
  if [ ! -f "$G/$n.exit" ] || [ ! -f "$G/$n.bits" ]; then
    echo "MISSING golden $n"; diff=$((diff + 1)); continue
  fi
  "$B/asm" < "$p" > "$W/p.rl"
  set +e
  "$W/tier2" "$G/arena/$n.bin" < "$W/p.rl" > "$W/out" 2> "$W/err"
  e=$?
  set -e
  if cmp -s "$W/out" "$G/$n.bits" && [ "$e" = "$(cat "$G/$n.exit")" ]; then
    same=$((same + 1))
  else
    diff=$((diff + 1))
    echo "DIFF $n: exit $e (want $(cat "$G/$n.exit"))"
  fi
done
echo "check_tier2: $same same, $diff different"
[ "$diff" = 0 ]
