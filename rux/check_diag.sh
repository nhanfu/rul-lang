#!/bin/sh
# rux/check_diag.sh: `rul check [--json] x.rux` (learn-from-blood F3): one JSON object with schema_version, the
# diagnostics with their place, and the fix when the compiler knows one.
R=$(cd "$(dirname "$0")/.." && pwd)
RUL=$R/rux/build/rul
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
cd "$W" || exit 1
printf 'cap STDIO\n\nentry fn main() -> i64 {\n  sys_exit(0)\n}\n' > ok.rux
printf 'cap STDIO\n\nentry fn main() -> i64 {\n  var x = y\n  sys_exit(0)\n}\n' > name.rux
printf 'cap STDIO\n\nregion a: i64 slot 1 len 8\n\nentry fn main() -> i64 {\n  var i = 9\n  a[i] = 0\n  sys_exit(0)\n}\n' > proof.rux
printf 'cap STDIO\n\nregion a: i64 slot 1 len 8\n\nfn set(r: region i64) -> i64 {\n  r[0] = 1\n  return 0\n}\n\nentry fn main() -> i64 {\n  set(a)\n  sys_exit(0)\n}\n' > mark.rux
cp ok.rux 'od "name\.rux'
pass=0; fail=0
case_() { # name exit-status file python-condition-on-d
  "$RUL" check --json "$3" > out 2> err; code=$?
  if [ "$code" = "$2" ] && python3 -I -c 'import json, sys
d = json.load(open("out", encoding="utf-8"))
assert d["schema_version"] == 1 and d["file"] == sys.argv[1], d
assert eval(sys.argv[2]), d' "$3" "$4"; then pass=$((pass+1)); else fail=$((fail+1)); echo "FAIL $1 (exit $code): $(cat out err)"; fi
}
case_ ok 0 ok.rux 'd["status"] == "ok" and d["diagnostics"] == []'
case_ name 1 name.rux 'd["status"] == "error" and d["diagnostics"][0]["line"] == 4 and d["diagnostics"][0]["column"] == 11 and "y" in d["diagnostics"][0]["message"] and d["diagnostics"][0]["fix"] is None'
case_ proof 1 proof.rux 'd["diagnostics"][0]["line"] == 7 and d["diagnostics"][0]["fix"]["kind"] == "hint" and "i < 8" in d["diagnostics"][0]["detail"]'
case_ mark 0 mark.rux 'd["status"] == "ok" and d["diagnostics"][0]["severity"] == "warning" and d["diagnostics"][0]["fix"] == {"kind": "insert", "line": 11, "column": 7, "text": "mut "}'
case_ quoting 0 'od "name\.rux' 'd["status"] == "ok"'
# the fix of the warning, applied, leaves no diagnostic
sed -i '11s/set(a)/set(mut a)/' mark.rux
case_ fixed 0 mark.rux 'd["diagnostics"] == []'
if "$RUL" check ok.rux > out 2>&1 && grep -qx 'ok: ok.rux' out; then pass=$((pass+1)); else fail=$((fail+1)); echo "FAIL text ok: $(cat out)"; fi
if "$RUL" check name.rux > out 2>&1; then fail=$((fail+1)); echo "FAIL text error"; else pass=$((pass+1)); fi
echo "diag: pass=$pass fail=$fail"
[ $fail -eq 0 ]
