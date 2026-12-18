#!/bin/sh
# selfhost/check_rux.sh [TEST...]: check the Rux compiler (selfhost/build/rux) against selfhost/tests/rux.
#
# For every tests/rux/NAME.rux (or the NAMEs given) it checks what exists:
#   NAME.ast   `rux --ast` output
#   NAME.rul   `rux` output text (unless NAME.hand exists: then NAME.rul is hand-lowered and only the .rl bytes are compared)
#   NAME.rl    the `.rl` bytes of `rux | asm` (with NAME.hand: the bytes of `asm < NAME.rul`)
#   NAME.err   the stderr of a failing `rux` run (exit code 1, empty stdout); with NAME.nocheck present, `rux --no-check`
#              must succeed and `asm | vfy` of its output must reject the program
# and that every output of `rux` passes `vfy` (unless NAME.err exists).
R=$(cd "$(dirname "$0")/.." && pwd)
B=$R/selfhost/build
T=$R/selfhost/tests/rux
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
pass=0; fail=0
bad() { echo "FAIL $1: $2"; fail=$((fail+1)); }
if [ $# -gt 0 ]; then names=$*; else names=$(cd "$T" && ls *.rux | sed 's/\.rux$//'); fi
for n in $names; do
  src=$T/$n.rux
  [ -f "$src" ] || { bad "$n" "missing $src"; continue; }
  ok=1
  if [ -f "$T/$n.ast" ]; then
    "$B/rux" "$n.rux" --ast < "$src" > "$W/ast" 2> "$W/err"
    cmp -s "$W/ast" "$T/$n.ast" || { bad "$n" "ast differs"; ok=0; }
  fi
  if [ -f "$T/$n.err" ]; then
    if "$B/rux" "$n.rux" < "$src" > "$W/out" 2> "$W/err"; then bad "$n" "rux accepted a program that must fail"; ok=0
    else
      [ -s "$W/out" ] && { bad "$n" "stdout not empty on error"; ok=0; }
      cmp -s "$W/err" "$T/$n.err" || { bad "$n" "error text differs: $(head -n 1 "$W/err")"; ok=0; }
    fi
    if [ -f "$T/$n.nocheck" ]; then
      if "$B/rux" "$n.rux" --no-check < "$src" > "$W/nc.rul" 2> "$W/err"; then
        if "$B/asm" < "$W/nc.rul" > "$W/nc.rl" 2> "$W/err" && "$B/vfy" < "$W/nc.rl" > /dev/null 2> "$W/err"; then
          bad "$n" "vfy accepts the --no-check output"; ok=0
        fi
      else bad "$n" "rux --no-check failed: $(head -n 1 "$W/err")"; ok=0; fi
    fi
    [ $ok = 1 ] && pass=$((pass+1))
    continue
  fi
  if ! "$B/rux" "$n.rux" < "$src" > "$W/out.rul" 2> "$W/err"; then bad "$n" "rux failed: $(head -n 1 "$W/err")"; continue; fi
  if [ -f "$T/$n.hand" ]; then
    "$B/asm" < "$T/$n.rul" > "$W/want.rl" 2> /dev/null || { bad "$n" "hand-lowered $n.rul does not assemble"; continue; }
  else
    if [ -f "$T/$n.rul" ]; then cmp -s "$W/out.rul" "$T/$n.rul" || { bad "$n" "rul text differs"; ok=0; }; fi
    [ -f "$T/$n.rl" ] && cp "$T/$n.rl" "$W/want.rl"
  fi
  if ! "$B/asm" < "$W/out.rul" > "$W/got.rl" 2> "$W/err"; then bad "$n" "asm rejects the output: $(head -n 1 "$W/err")"; continue; fi
  if ! "$B/vfy" < "$W/got.rl" > /dev/null 2> "$W/err"; then bad "$n" "vfy rejects the output: $(head -n 1 "$W/err")"; ok=0; fi
  if [ -f "$W/want.rl" ]; then cmp -s "$W/got.rl" "$W/want.rl" || { bad "$n" ".rl bytes differ"; ok=0; }; fi
  [ $ok = 1 ] && pass=$((pass+1))
done
echo "rux tests: pass=$pass fail=$fail"
[ $fail -eq 0 ]
