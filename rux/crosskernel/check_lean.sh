#!/bin/sh
D=$(cd "$(dirname "$0")" && pwd)
LEAN_PROOF=${LEAN_PROOF:-$(cd "$D/../../tools/lean" && pwd)}
PATH=$HOME/.elan/bin:$PATH
PARTS=${PARTS:-agreement theorems}
export LEAN_PROOF PATH PYTHONDONTWRITEBYTECODE=1
if [ "$1" = --trials ]; then exec python3 "$D/lean_trials.py"; fi
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
pass=0; fail=0
result() {
  if [ "$2" = 0 ]; then pass=$((pass+1)); else echo "FAIL part $1"; fail=$((fail+1)); fi
}
( cd "$LEAN_PROOF" && lake build crosschecker ) > "$W/build" 2>&1; code=$?
[ $code = 0 ] || { rm -f "$LEAN_PROOF/.lake/build/bin/crosschecker"; grep '^error' "$W/build" | head -n 4; }
result build $code
for name in $PARTS; do
  ( python3 "$D/lean_$name.py" > "$W/$name" 2>&1; echo $? > "$W/$name.code" ) &
done
wait
for name in $PARTS; do
  cat "$W/$name"
  result $name "$(cat "$W/$name.code")"
done
echo "lean checker: pass=$pass fail=$fail"
[ $fail -eq 0 ]
