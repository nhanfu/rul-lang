#!/bin/bash
R=$(cd "$(dirname "$0")/.." && pwd)
S=$R/selfhost
T=$S/tests/arena
L=${LEAN_PROOF:-$HOME/projects/lean-proof}
STEPS=${STEPS:-1500}
SEEDS=${SEEDS:-"1 2 3 4 5 6"}
PATH=$HOME/.elan/bin:$PATH
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
bad=0
fail() { echo "FAIL $1"; bad=1; }
LIB=${LIB:-$R/stdlib}
export R S T W LIB

if [ -d "$L" ]; then
  sh "$L/check_arena.sh" > "$W/lean" 2>&1 || fail "the Lean theorems: $(tail -n 1 "$W/lean")"
  tail -n 1 "$W/lean"
  (cd "$L" && lake build arena_step) > "$W/step" 2>&1 || fail "arena_step does not build: $(tail -n 1 "$W/step")"
fi
STEP=$L/.lake/build/bin/arena_step
[ -x "$STEP" ] || { echo "FAIL no arena_step in $L (set LEAN_PROOF)"; exit 1; }
export STEP

"$S/build/rulc" "$T/drive.rux" "$W/drive" 2> "$W/err" || fail "drive.rux does not build: $(head -n 1 "$W/err")"
"$S/build/rux" drive.rux --oblig "--lib=$R/stdlib" < "$T/drive.rux" 2> /dev/null | "$S/build/oblig" > "$W/proof" 2>&1 || fail "drive.rux is not proved"
echo "driver: $(tail -n 1 "$W/proof")"

same() {
  awk -v seed="$1" -v n="$2" -f "$T/ops.awk" > "$W/ops.$1"
  timeout 50 "$STEP" < "$W/ops.$1" > "$W/model.$1" || echo "the model stops with $?"
  timeout 50 "$W/drive" < "$W/ops.$1" > "$W/lib.$1" || echo "the library stops with $?"
  want=$(wc -l < "$W/ops.$1")
  [ "$(wc -l < "$W/model.$1")" = "$want" ] && cmp -s "$W/model.$1" "$W/lib.$1" && echo same || echo "seed $1 differs at $(cmp "$W/model.$1" "$W/lib.$1" 2>&1)"
}
export -f same
echo "$SEEDS" | tr ' ' '\n' | xargs -P 4 -I{} bash -c "same {} $STEPS" > "$W/random"
grep -v '^same$' "$W/random" && fail "the library differs from the model"
echo "random: $(grep -c '^same$' "$W/random") of $(echo $SEEDS | wc -w) seeds same, $(cat "$W"/ops.* | wc -l) operations"

wrong() {
  IFS='|' read -r name fn from to <<< "$1"
  mkdir -p "$W/w/$name/rux"
  awk -v fn="$fn" -v from="$from" -v to="$to" '
    function swap(s,  i, out) { out = ""; while (i = index(s, from)) { out = out substr(s, 1, i - 1) to; s = substr(s, i + length(from)); hits++ } return out s }
    { if ($0 ~ /^fn /) here = (fn == "*" || index($0, "fn " fn "<") == 1); text = text $0 "\n"; if ($0 == "}" || $0 == "") { if (here || fn == "*") { gsub(/[ \n]+/, " ", text); text = swap(text) "\n" } printf "%s", text; text = "" } }
    END { printf "%s", text; exit hits ? 0 : 3 }' "$R/stdlib/rux/arena.rux" > "$W/w/$name/rux/arena.rux" || { echo "missed $name: the edit does not apply"; return; }
  "$S/build/rulc" --no-kernel "--lib=$W/w/$name" "$T/drive.rux" "$W/w/$name/drive" 2> "$W/w/$name/err" || { echo "missed $name: it does not build: $(head -n 1 "$W/w/$name/err")"; return; }
  timeout 50 "$W/w/$name/drive" < "$W/ops.$2" > "$W/w/$name/out" 2> /dev/null
  code=$?
  [ $code = 0 ] || { echo "missed $name: it stops with $code, which is not a wrong answer"; return; }
  at=$(cmp "$W/model.$2" "$W/w/$name/out" 2>&1 | sed 's/.* //')
  [ -z "$at" ] && echo "same $name" || echo "caught $name at line $at of $(wc -l < "$W/w/$name/out")"
}
export -f wrong
first=${SEEDS%% *}
xargs -d '\n' -P 6 -I{} bash -c 'wrong "$1" "$2"' _ {} "$first" < "$T/wrong.txt" > "$W/wrong"
[ -n "$SHOW" ] && sort "$W/wrong"
grep '^missed\|^same' "$W/wrong" && fail "a wrong library is not caught"
bash -c 'wrong "$1" "$2"' _ 'no_change|*|used|used' "$first" | grep -q '^same no_change$' || fail "the library with an edit that changes nothing is not the same as the model"
echo "wrong libraries: $(grep -c '^caught' "$W/wrong") of $(wc -l < "$T/wrong.txt") caught"

off() {
  sed "s/^fn rx::ow_fail(.*/&\n  if rule == $1 {\n    return 0\n  }/" "$S/rux.rux" > "$W/$1.rux"
  (cd "$S" && "$S/build/rux" rux.rux "--lib=$R/stdlib" "--lib=$S/rux" "--lib=$R" < "$W/$1.rux") 2> "$W/$1.err" | "$S/build/asm" 2>> "$W/$1.err" | "$S/build/x64" > "$W/$1.bin" 2>> "$W/$1.err"
  chmod +x "$W/$1.bin"
  cd "$S/tests/rux"
  "$W/$1.bin" own_flow.rux "--lib=$R/stdlib" < own_flow.rux > /dev/null 2>&1 || { echo "missed $1: the compiler without the rule does not work"; return; }
  while read -r rule test; do
    [ "$rule" = "$1" ] || continue
    "$S/build/rux" "$test.rux" "--lib=$LIB" "--lib=$R/stdlib" < "$test.rux" 2>&1 > /dev/null | cmp -s - "$test.err" || echo "missed $1: $test does not pass with the rule on"
    timeout 20 "$W/$1.bin" "$test.rux" "--lib=$LIB" "--lib=$R/stdlib" < "$test.rux" > /dev/null 2> "$W/$1.out"
    code=$?
    if cmp -s "$W/$1.out" "$test.err"; then echo "missed $1: $test still passes with the rule off"
    elif [ $code -gt 1 ]; then echo "missed $1: the compiler without the rule stops with $code on $test"
    else echo "caught $1 $test: exit $code $(head -n 1 "$W/$1.out")"; fi
  done < "$T/rules.txt"
}
export -f off
rules=$(sed -n 's/^const \(OW_[A-Z]*\) = .*/\1/p' "$S/rux.rux")
for r in $rules; do grep -q "^$r " "$T/rules.txt" || fail "the rule $r has no test"; done
echo $rules | tr ' ' '\n' | xargs -P 6 -I{} bash -c 'off {}' > "$W/off"
[ -n "$SHOW" ] && sort "$W/off"
grep '^missed' "$W/off" && fail "a rule that is off is not seen"
echo "rules off: $(echo $rules | wc -w) rules, $(grep -c '^caught' "$W/off") of $(wc -l < "$T/rules.txt") tests fail as they must"
[ $bad = 0 ] && echo "check_arena: ok" || echo "check_arena: failed"
exit $bad
