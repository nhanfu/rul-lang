#!/bin/sh
R=$(cd "$(dirname "$0")/.." && pwd)
B=$R/selfhost/build
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
pass=0; fail=0
ok() { pass=$((pass+1)); }
bad() { echo "FAIL $1"; fail=$((fail+1)); }
n=bad_counter
T=$R/selfhost/tests/proof

(cd "$T" && RUX_OBLIG_CACHE= "$B/rulc" $n.rux "$W/default") > /dev/null 2> "$W/err" && bad "the default accepts $n" || ok
cmp -s "$W/err" "$T/$n.err" && ok || bad "the default gives another refusal: $(head -n 1 "$W/err")"
[ ! -e "$W/default" ] && ok || bad "a refused program is written"

(cd "$T" && "$B/rulc" --dev $n.rux "$W/dev") > /dev/null 2> "$W/err" && [ -x "$W/dev" ] && ok || bad "--dev does not build $n: $(head -n 1 "$W/err")"
grep -q "$n.rux is NOT PROVED" "$W/err" && ok || bad "--dev prints no warning"
(cd "$T" && "$B/rulc" --no-kernel $n.rux "$W/nk") > /dev/null 2>&1 && cmp -s "$W/dev" "$W/nk" && ok || bad "--dev is not the build with the run-time checks"

echo "dev mode tests: pass=$pass fail=$fail"
[ $fail -eq 0 ]
