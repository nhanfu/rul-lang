#!/bin/sh
# selfhost/port_check/forward_call/run.sh: a function may call a function defined LATER in the same file.
# rux lowers such a call with the callee after the caller in the module, and `rul check --module` must accept
# it: the verifier needs CAP_DIVERGE for a call to a function that is not earlier in the module, and rux must
# order the Func blocks so that every call reaches an earlier one unless the program is recursive.
#   fwd_plain.rux:     a bounded callee with no loop, defined after its caller
#   fwd_bounded.rux:   the callee has a `while ... @bound(16)` loop, no cap needed
#   fwd_unbounded.rux: the callee has an unbounded `loop`, the program declares `cap DIVERGE`
#   fwd_chain.rux:     a chain a -> b -> c where each callee is defined after its caller
R=$(cd "$(dirname "$0")/../../.." && pwd)
B=$R/selfhost/build
D=$R/selfhost/port_check/forward_call
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
pass=0; fail=0
for n in fwd_plain fwd_bounded fwd_unbounded fwd_chain; do
  if ! "$B/rux" < "$D/$n.rux" > "$W/$n.rul" 2> "$W/$n.err"; then
    echo "FAIL $n: rux: $(head -n 1 "$W/$n.err")"; fail=$((fail+1)); continue
  fi
  out=$("$B/rul" check --module "$W/$n.rul" 2>&1)
  case $out in
    "[RUL CHECK OK]"*) pass=$((pass+1)) ;;
    *) echo "FAIL $n: $(echo "$out" | head -n 1)"; fail=$((fail+1)) ;;
  esac
done
echo "forward_call: pass=$pass fail=$fail"
[ "$fail" = 0 ]
