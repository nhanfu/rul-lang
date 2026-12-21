#!/bin/sh
# selfhost/port_check/f64_extern/run.sh: an f64 parameter (or a let-bound f64 local) passed as an argument of an extern
# function with an f64 parameter must lower to an f64 operand. Before the fix the lowering copied the parameter with
# `Add %0 0` (typed i64), so `rux | asm | vfy` and `rulc` rejected the program with ElementTypeMismatch.
#   param.rux, let_local.rux: rux | asm | vfy must pass, rulc must build, and the program must exit with the code in
#   the loop (param: cos(0.0) = 1.0, times 10 = 10; let_local: cos(cos(0.0)) = 0.54, times 10 = 5)
R=$(cd "$(dirname "$0")/../../.." && pwd)
B=$R/selfhost/build
D=$R/selfhost/port_check/f64_extern
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
pass=0; fail=0
bad() { echo "FAIL $1: $2"; fail=$((fail+1)); }
for n in param:10 let_local:5; do
  want=${n#*:}; n=${n%:*}
  if ! "$B/rux" < "$D/$n.rux" > "$W/$n.rul" 2> "$W/$n.err"; then bad "$n" "rux: $(head -n 1 "$W/$n.err")"; continue; fi
  "$B/asm" < "$W/$n.rul" > "$W/$n.rl" && "$B/vfy" < "$W/$n.rl" > /dev/null 2> "$W/$n.err" || { bad "$n" "asm/vfy: $(head -n 1 "$W/$n.err")"; continue; }
  if ! "$B/rulc" "$D/$n.rux" "$W/$n.exe" 2> "$W/$n.err"; then bad "$n" "rulc: $(head -n 1 "$W/$n.err")"; continue; fi
  "$W/$n.exe" > /dev/null 2>&1; code=$?
  if [ "$code" = "$want" ]; then pass=$((pass+1)); else bad "$n" "exit code $code, want $want"; fi
done
echo "f64_extern: pass=$pass fail=$fail"
[ "$fail" = 0 ]
