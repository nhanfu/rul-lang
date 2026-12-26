#!/bin/sh
R=$(cd "$(dirname "$0")/.." && pwd)
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
pass=0; fail=0
bad() { echo "FAIL $1"; fail=$((fail+1)); }
ok() { pass=$((pass+1)); }
f=$R/examples/join/nested.rux
if "$R/selfhost/build/rulc" "$f" "$W/exe" > "$W/build" 2>&1 && [ ! -s "$W/build" ]; then ok; else bad "nested builds"; fi
"$W/exe" > /dev/null 2>&1; code=$?
if [ "$code" = 5 ]; then ok; else bad "nested exit $code, expected 5"; fi
sed 's/^  cost .*$/  cost 4 * n * m + 4 * n + 3/' "$f" > "$W/less.rux"
if "$R/selfhost/build/rulc" "$W/less.rux" "$W/exe2" > "$W/build2" 2>&1; then bad "one less builds"; else ok; fi
grep -q "error: the cost of \`join\` may be higher than its clause" "$W/build2" && ok || bad "one less: another message"
echo "join: pass=$pass fail=$fail"
[ $fail -eq 0 ]
