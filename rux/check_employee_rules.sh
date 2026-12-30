#!/bin/bash
# Usage: bash rux/check_employee_rules.sh, or rux/check_employee_rules.sh (bash, not sh: it uses bash syntax).
R=$(cd "$(dirname "$0")/.." && pwd)
B=$R/rux/build
A=${APP:-$R/examples/employee}
T=$R/rux/tests/employee
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
export RUX_OBLIG_CACHE=$W/cache B W A R
refuse() {
  IFS=$'\t' read -r name file fn old new want <<< "$1"
  D=$W/t.$name; mkdir "$D"; cp -r "$A/." "$D"
  old=$old new=$new awk -v fn="fn $fn(" 'BEGIN { old = ENVIRON["old"]; new = ENVIRON["new"] }
    index($0, fn) == 1 { on = 1 }
    on && !done && (i = index($0, old)) { $0 = substr($0, 1, i - 1) new substr($0, i + length(old)); done = 1 }
    { print }
    END { exit !done }' "$A/$file" > "$D/$file" || { echo "FAIL $name: $fn does not have the text: $old"; return; }
  cd "$D" || return
  if "$B/rulc" employee.rux exe > /dev/null 2> err || [ -e exe ]; then echo "FAIL $name: accepted"; return; fi
  "$B/rux" employee.rux --oblig-data "--lib=$R/stdlib" "--lib=$R/rux/rux" "--lib=$R" < employee.rux 2> err | "$B/oblig" > /dev/null 2> refused
  grep -qxF "   | cannot show $want" <(sed 's/ for this argument$//' refused) || { echo "FAIL $name: another refusal: $(head -n 1 err) $(grep -m 1 'cannot show' refused)"; return; }
  echo "PASS $name"
}
export -f refuse
{
  if "$B/rulc" "$A/employee.rux" "$W/exe" > /dev/null 2> "$W/err" && ! grep -q 'NOT VERIFIED' "$W/err"; then echo "PASS employee_is_proved"
  else echo "FAIL employee_is_proved: $(head -n 1 "$W/err")"; fi
  cat "$T"/*.tsv | tr '\n' '\0' | xargs -0 -P "${JOBS:-4}" -I{} bash -c 'refuse "$1"' _ {}
} > "$W/log"
sort "$W/log"
pass=$(grep -c '^PASS' "$W/log"); fail=$(grep -vc '^PASS' "$W/log")
want=$(($(cat "$T"/*.tsv | wc -l) + 1))
echo "employee rules: pass=$pass fail=$fail"
[ "$fail" -eq 0 ] && [ "$pass" -eq "$want" ]
