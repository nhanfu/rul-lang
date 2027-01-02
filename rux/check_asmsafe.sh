#!/bin/sh
# rux/check_asmsafe.sh: the checker of `asm fn` (rux/asmsafe.rux, doc/design/asm-memory-safety.md) is proved by the
# Rux kernel and gives, for every file of rux/tests/asmsafe, the lines and the exit status named in its header.
# Each rule has a program there that breaks it. Usage: rux/check_asmsafe.sh (after rux/bootstrap.sh)
R=$(cd "$(dirname "$0")/.." && pwd)
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
"$R/rux/build/ruxc" "$R/rux/asmsafe.rux" "$W/asmsafe" 2> "$W/err" || {
  echo "check_asmsafe: rux/asmsafe.rux does not build"; grep -v warning "$W/err" | head -20; exit 1; }
pass=0; fail=0
for f in "$R"/rux/tests/asmsafe/*.rasm; do
  out=$("$W/asmsafe" < "$f" 2>&1); rc=$?
  want=$(sed -n 's/^; expect: //p' "$f")
  wrc=$(sed -n 's/^; exit: //p' "$f")
  if [ "$out" = "$want" ] && [ "$rc" = "$wrc" ]; then
    pass=$((pass + 1))
  else
    fail=$((fail + 1))
    echo "FAIL ${f##*/}: exit $rc, want $wrc"
    echo "$out"
  fi
done
echo "check_asmsafe: pass=$pass fail=$fail"
[ $fail = 0 ] && [ $pass -gt 0 ]
