#!/bin/sh
# rux/check_derive.sh: the programs that use `@derive(Json)` build with the proof (rulc, which `rul test` cannot ask of
# a program with `data`), and run to their exit status.
R=$(cd "$(dirname "$0")/.." && pwd)
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
pass=0; fail=0
for n in derive_json derive_json_refuse derive_module; do
  if (cd "$R/rux/tests/rux" && "$R/rux/build/rulc" $n.rux "$W/$n") > "$W/log" 2>&1; then
    "$W/$n" > /dev/null 2>&1
    rc=$?
    if [ $rc = 42 ]; then pass=$((pass+1)); echo "PASS $n"; else fail=$((fail+1)); echo "FAIL $n: exit $rc"; fi
  else
    fail=$((fail+1)); echo "FAIL $n: $(head -n 1 "$W/log")"
  fi
done
echo "derive: pass=$pass fail=$fail"
[ $fail = 0 ]
