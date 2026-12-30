#!/bin/bash
# Usage: bash rux/check_arena_grow.sh, or rux/check_arena_grow.sh (bash, not sh: it uses bash syntax).
R=$(cd "$(dirname "$0")/.." && pwd)
S=$R/rux
T=$S/tests/arena
L=${LEAN_PROOF:-$R/tools/lean}
LIB=${LIB:-$R/stdlib}
STEPS=${STEPS:-1200}
SEEDS=${SEEDS:-"1 2 3 4 full wide"}
PATH=$HOME/.elan/bin:$PATH
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
bad=0
fail() { echo "FAIL $1"; bad=1; }
export R S T W LIB
. "$S/run_cache.sh"
export -f gate_sum gate_store run_key cached_run
JOBS=${JOBS:-$(nproc 2> /dev/null || echo 6)}

if [ -d "$L" ]; then
  cached_lean "$L" "$W/lean" || fail "the Lean theorems: $(tail -n 1 "$W/lean")"
  tail -n 1 "$W/lean"
  (cd "$L" && lake build arena_seg) > "$W/step" 2>&1 || fail "arena_seg does not build: $(tail -n 1 "$W/step")"
fi
STEP=$L/.lake/build/bin/arena_seg
[ -x "$STEP" ] || { echo "FAIL no arena_seg in $L (set LEAN_PROOF)"; exit 1; }
export STEP

"$S/build/rulc" "--lib=$LIB" "$T/grow_drive.rux" "$W/drive" 2> "$W/err" || fail "grow_drive.rux does not build: $(head -n 1 "$W/err")"
"$S/build/rux" grow_drive.rux --oblig "--lib=$LIB" < "$T/grow_drive.rux" 2> /dev/null | "$S/build/oblig" > "$W/proof" 2>&1 || fail "grow_drive.rux is not proved"
echo "driver: $(tail -n 1 "$W/proof")"

same() {
  awk -v seed="$1" -v n="$2" -f "$T/grow_ops.awk" > "$W/ops.$1"
  cached_run "$STEP" "$W/ops.$1" "$W/model.$1" || echo "the model stops with $?"
  cached_run "$W/drive" "$W/ops.$1" "$W/lib.$1" || echo "the library stops with $?"
  want=$(wc -l < "$W/ops.$1")
  [ "$(wc -l < "$W/model.$1")" = "$want" ] && cmp -s "$W/model.$1" "$W/lib.$1" && echo same || echo "seed $1 differs at $(cmp "$W/model.$1" "$W/lib.$1" 2>&1)"
}
export -f same
first=${SEEDS%% *}
same "$first" "$STEPS" > "$W/random.first"
echo "$SEEDS" | tr ' ' '\n' | tail -n +2 | xargs -P 4 -I{} bash -c "same {} $STEPS" > "$W/random.rest" &

wrong() {
  IFS='|' read -r name fn from to <<< "$1"
  mkdir -p "$W/w/$name/rux"
  awk -v fn="$fn" -v from="$from" -v to="$to" '
    function swap(s,  i, out) { out = ""; while (i = index(s, from)) { out = out substr(s, 1, i - 1) to; s = substr(s, i + length(from)); hits++ } return out s }
    { if ($0 ~ /^fn /) here = (fn == "*" || index($0, "fn " fn "<") == 1 || index($0, "fn " fn "(") == 1); text = text $0 "\n"; if ($0 == "}" || $0 == "") { if (here || fn == "*") { gsub(/[ \n]+/, " ", text); text = swap(text) "\n" } printf "%s", text; text = "" } }
    END { printf "%s", text; exit hits ? 0 : 3 }' "$LIB/rux/strpool.rux" > "$W/w/$name/rux/strpool.rux" || { echo "missed $name: the edit does not apply"; return; }
  "$S/build/rulc" --no-kernel "--lib=$W/w/$name" "$T/grow_drive.rux" "$W/w/$name/drive" 2> "$W/w/$name/err" || { echo "missed $name: it does not build: $(head -n 1 "$W/w/$name/err")"; return; }
  cached_run "$W/w/$name/drive" "$W/ops.$2" "$W/w/$name/out" 2> /dev/null
  code=$?
  [ $code = 61 ] && { echo "caught $name: its own check stops it with 61"; return; }
  [ $code = 0 ] || { echo "missed $name: it stops with $code, which is not a wrong answer"; return; }
  at=$(cmp "$W/model.$2" "$W/w/$name/out" 2>&1 | sed 's/.* //')
  [ -z "$at" ] && echo "same $name" || echo "caught $name at line $at of $(wc -l < "$W/w/$name/out")"
}
export -f wrong
bash -c 'wrong "$1" "$2"' _ 'no_change|*|held|held' "$first" > "$W/unchanged" &
xargs -d '\n' -P "$JOBS" -I{} bash -c 'wrong "$1" "$2"' _ {} "$first" < "$T/grow_wrong.txt" > "$W/wrong"
wait
cat "$W/random.first" "$W/random.rest" > "$W/random"
grep -v '^same$' "$W/random" && fail "the library differs from the model"
echo "random: $(grep -c '^same$' "$W/random") of $(echo $SEEDS | wc -w) seeds same, $(cat "$W"/ops.* | wc -l) operations"
[ -n "$SHOW" ] && sort "$W/wrong"
grep '^missed\|^same' "$W/wrong" && fail "a wrong library is not caught"
grep -q '^same no_change$' "$W/unchanged" || fail "the library with an edit that changes nothing is not the same as the model"
echo "wrong libraries: $(grep -c '^caught' "$W/wrong") of $(wc -l < "$T/grow_wrong.txt") caught"

[ $bad = 0 ] && echo "check_arena_grow: ok" || echo "check_arena_grow: failed"
exit $bad
