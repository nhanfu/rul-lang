#!/bin/sh
D=$(cd "$(dirname "$0")" && pwd)
R=$(cd "$D/../.." && pwd)
L=${LEAN_PROOF:-$HOME/projects/lean-proof}
T=${TABLE:-$R/selfhost/design/math-library.md}
PATH=$HOME/.elan/bin:$PATH
export PYTHONDONTWRITEBYTECODE=1
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
theorems() {
  python3 "$D/table.py" lean "$T" > "$W/Uses.lean" && sh "$L/check_math.sh" "$W/Uses.lean"
}
start() {
  name=$1; shift
  ( "$@" > "$W/$name.out" 2>&1; echo $? > "$W/$name.code" ) &
}
start table python3 "$D/table.py" check "$T" "$D/math.rux" "$L/RulSem/Math.lean"
start lean theorems
start tests python3 "$D/test_math.py"
wait
pass=0; fail=0
for name in table lean tests; do
  cat "$W/$name.out"
  if [ "$(cat "$W/$name.code")" = 0 ]; then pass=$((pass+1)); else echo "FAIL part $name"; fail=$((fail+1)); fi
done
echo "math: pass=$pass fail=$fail"
[ $fail -eq 0 ]
