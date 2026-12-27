#!/bin/sh
# rux/check_case_kinds.sh: the cases of `rul test` stand for the files of check_rux.sh (doc/design/rux-test.md, step S3).
# In a copy of rux/tests/rux, one test of each combination of files beside it is turned into a case with
# rux/tests/convert_cases.py; `rul test` must pass every one. Then each key and section of each of these cases is
# changed by one byte, one at a time, and `rul test` must then fail the case; `rul test --bless` must leave a case that
# passes as it is, and give back a section of compiler output that was changed. This script is a tool of the migration
# and goes away with check_rux.sh (step S7).
R=$(cd "$(dirname "$0")/.." && pwd)
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
# the same place below a root as in the repository, for the paths of `link` that go up to stdlib
mkdir -p "$W/r/rux/tests"
cp -r "$R/rux/tests/rux" "$W/r/rux/tests/rux"
ln -s "$R/stdlib" "$W/r/stdlib"
cd "$W/r/rux/tests/rux" || exit 2
# one test of each combination of keys and sections (before step S4: of files beside the test), the first name in the
# order of ls; tests that are not cases yet are converted first
names=$(for f in *.rux; do n=${f%.rux}
  if grep -q '^# case$' "$f"; then
    k=$(awk 'c && /^# --- / { sec = 1; print "s:" substr($0, 7); next } c && !sec { t = substr($0, 3); sub(/:.*/, "", t); print t } /^# case$/ { c = 1 }' "$f" | sort -u | tr '\n' '.')
  else
    k=; for e in ast rul rl hand err nocheck verr out in code proved absent conv gold link module args runargs; do [ -f "$n.$e" ] && k="$k.$e"; done
  fi
  echo "$k $n"; done | sort -k1,1 -s | awk '$1 != last { print $2; last = $1 }')
todo=$(for n in $names; do grep -q '^# case$' "$n.rux" || echo "$n"; done)
[ -z "$todo" ] || python3 "$R/rux/tests/convert_cases.py" . $todo > /dev/null || exit 1
fail=0
for n in $names; do
  if ! "$R/rux/build/rul" test "$n.rux" > "$W/out" 2>&1; then echo "FAIL $n: the case does not pass"; sed 's/^/    /' "$W/out" | head -n 8; fail=$((fail+1)); continue; fi
  # every line of the block after `# case` that holds an expected value, one at a time: change its last byte (or add one),
  # and the case must fail. Not changed: the names of keys and sections, the keys that name files or other tests (hand,
  # args, link), the lines of `absent` (a longer text is still absent), and `exit` without `stdout` (check_rux.sh too
  # reads NAME.code only with NAME.out)
  kept=0
  for i in $(awk 'c && /^# --- / { s = substr($0, 7); next }
      c && s == "" && /^# (refuse|nocheck|verify-refuse|module|proved|noeol|hand: |args: |link: )/ { next }
      c && s == "" && /^# exit: / && !out { next }
      c && s != "absent" { print NR }
      /^# case$/ { c = 1; s = "" }' out=$(grep -ac '^# --- stdout$' "$n.rux") "$n.rux"); do
    cp "$n.rux" "$W/keep"
    awk -v k=$i 'NR == k { if ($0 == "#") $0 = "# x"; else $0 = $0 "x" } { print }' "$W/keep" > "$n.rux"
    if "$R/rux/build/rul" test "$n.rux" > "$W/out" 2>&1; then echo "FAIL $n: line $i of the block changed, and the case still passes: $(sed -n "${i}p" "$W/keep")"; kept=1; fi
    cp "$W/keep" "$n.rux"
  done
  # --bless on a case that passes writes the same bytes, and gives back a section that was changed
  cp "$n.rux" "$W/keep"
  "$R/rux/build/rul" test --bless "$n.rux" > "$W/out" 2>&1
  cmp -s "$n.rux" "$W/keep" || { echo "FAIL $n: --bless changes a case that passes:"; diff "$W/keep" "$n.rux" | head -n 6; kept=1; }
  i=$(awk 'c && /^# --- (rul|ast|stdout|stderr)$/ { print NR + 1; exit } /^# case$/ { c = 1 }' "$n.rux")
  if [ -n "$i" ] && [ "$i" -le "$(wc -l < "$n.rux")" ] && ! sed -n "${i}p" "$n.rux" | grep -q '^# --- '; then
    awk -v k=$i 'NR == k { if ($0 == "#") $0 = "# x"; else $0 = $0 "x" } { print }' "$W/keep" > "$n.rux"
    "$R/rux/build/rul" test --bless "$n.rux" > "$W/out" 2>&1
    cmp -s "$n.rux" "$W/keep" || { echo "FAIL $n: --bless does not give back line $i:"; diff "$W/keep" "$n.rux" | head -n 6; kept=1; }
    cp "$W/keep" "$n.rux"
  fi
  [ $kept = 0 ] || fail=$((fail+1))
done
echo "case kinds: $(echo $names | wc -w) combinations, $fail failed"
[ $fail = 0 ]
