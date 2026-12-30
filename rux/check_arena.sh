#!/bin/bash
# Usage: bash rux/check_arena.sh, or rux/check_arena.sh (bash, not sh: it uses bash syntax).
R=$(cd "$(dirname "$0")/.." && pwd)
S=$R/rux
T=$S/tests/arena
L=${LEAN_PROOF:-$R/tools/lean}
PATH=$HOME/.elan/bin:$PATH
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
bad=0
fail() { echo "FAIL $1"; bad=1; }
LIB=${LIB:-$R/stdlib}
export R S T W LIB
. "$S/run_cache.sh"

if [ -d "$L" ]; then
  cached_lean "$L" "$W/lean" || fail "the Lean theorems: $(tail -n 1 "$W/lean")"
  tail -n 1 "$W/lean"
fi

off() {
  # a copy of the compiler (rux.rux and its modules in rx/, module-state.md section 12) whose ow_fail ignores rule $1
  mkdir -p "$W/$1/rx"; cp "$S/rux.rux" "$W/$1/"; cp "$S"/rx/*.rux "$W/$1/rx/"
  q=$1; grep -q "^const $1 = " "$S/rx/defs.rux" && q="defs::$1"
  for f in "$W/$1/rux.rux" "$W/$1"/rx/*.rux; do sed -i "s/^fn \(rx::\)\{0,1\}ow_fail(.*/&\n  if rule == $q {\n    return 0\n  }/" "$f"; done
  (cd "$W/$1" && "$S/build/rux" rux.rux "--lib=$R/stdlib" "--lib=$S/rux" "--lib=$R" < rux.rux) 2> "$W/$1.err" | "$S/build/asm" 2>> "$W/$1.err" | "$S/build/x64" > "$W/$1.bin" 2>> "$W/$1.err"
  chmod +x "$W/$1.bin"
  cd "$S/tests/rux"
  "$W/$1.bin" own_flow.rux "--lib=$R/stdlib" < own_flow.rux > /dev/null 2>&1 || { echo "missed $1: the compiler without the rule does not work"; return; }
  while read -r rule test; do
    [ "$rule" = "$1" ] || continue
    # the expected message is the stderr section of the `# case` block of the test (doc/design/rux-test.md, section 6)
    sh "$S/tests/case_part.sh" "$test.rux" stderr > "$W/$1.want"
    "$S/build/rux" "$test.rux" "--lib=$LIB" "--lib=$R/stdlib" < "$test.rux" 2>&1 > /dev/null | cmp -s - "$W/$1.want" || echo "missed $1: $test does not pass with the rule on"
    timeout 20 "$W/$1.bin" "$test.rux" "--lib=$LIB" "--lib=$R/stdlib" < "$test.rux" > /dev/null 2> "$W/$1.out"
    code=$?
    if cmp -s "$W/$1.out" "$W/$1.want"; then echo "missed $1: $test still passes with the rule off"
    elif [ $code -gt 1 ]; then echo "missed $1: the compiler without the rule stops with $code on $test"
    else echo "caught $1 $test: exit $code $(head -n 1 "$W/$1.out")"; fi
  done < "$T/rules.txt"
}
export -f off
rules=$(sed -n 's/^const \(OW_[A-Z]*\) = .*/\1/p' "$S/rux.rux" "$S"/rx/*.rux)
for r in $rules; do grep -q "^$r " "$T/rules.txt" || fail "the rule $r has no test"; done
echo $rules | tr ' ' '\n' | xargs -P 6 -I{} bash -c 'off {}' > "$W/off"
[ -n "$SHOW" ] && sort "$W/off"
grep '^missed' "$W/off" && fail "a rule that is off is not seen"
echo "rules off: $(echo $rules | wc -w) rules, $(grep -c '^caught' "$W/off") of $(wc -l < "$T/rules.txt") tests fail as they must"
[ $bad = 0 ] && echo "check_arena: ok" || echo "check_arena: failed"
exit $bad
