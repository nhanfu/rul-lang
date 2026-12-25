#!/bin/sh
# selfhost/port_check/lease_elem/run.sh: `lease r { ... }` on a region whose element type is not u8 must lower to a
# RegionLease (and RegionEndLease) of that element type. Before the fix the lease always lowered to `u8x1`, so
# `rux | asm | vfy` and `rulc` rejected lease_elem.rux with ElementTypeMismatch. The program exits with 17.
R=$(cd "$(dirname "$0")/../../.." && pwd)
B=$R/selfhost/build
D=$R/selfhost/port_check/lease_elem
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
pass=0; fail=0
bad() { echo "FAIL $1: $2"; fail=$((fail+1)); }
n=lease_elem
if ! "$B/rux" < "$D/$n.rux" > "$W/$n.rul" 2> "$W/$n.err"; then bad "$n" "rux: $(head -n 1 "$W/$n.err")"
else
  "$B/asm" < "$W/$n.rul" > "$W/$n.rl" && "$B/vfy" < "$W/$n.rl" > /dev/null 2> "$W/$n.err" || bad "$n" "asm/vfy: $(head -n 1 "$W/$n.err")"
  if ! "$B/rulc" --allow-unverified "$D/$n.rux" "$W/$n.exe" 2> "$W/$n.err"; then bad "$n" "rulc: $(head -n 1 "$W/$n.err")"
  else
    "$W/$n.exe" > /dev/null 2>&1; code=$?
    if [ "$code" = 17 ]; then pass=$((pass+1)); else bad "$n" "exit code $code, want 17"; fi
  fi
fi
echo "lease_elem: pass=$pass fail=$fail"
[ "$fail" = 0 ]
