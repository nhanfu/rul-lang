#!/bin/sh
# selfhost/port_check/dotted_region/run.sh: a region whose name contains a dot (hex.in, std.io.in) must work everywhere a
# region is expected: len, grow, free, move, drop, lease, new, indexing, and in link modules (import/export region).
# Enum members keep their dotted form (hex.last, Mode.busy), and a dot after an enum name resolves to the region when a
# region of that name is declared.
#   dotted.rux  the program with dotted region names; plain.rux is the same program with `.` replaced by `_`
#   both must compile (rux | asm | vfy), build with rulc, and exit with 26 (sys_exit)
#   link_lib.rux / link_app.rux: an exported and an imported dotted region; rul link + rul run must print Output_i64=15
R=$(cd "$(dirname "$0")/../../.." && pwd)
B=$R/selfhost/build
D=$R/selfhost/port_check/dotted_region
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
pass=0; fail=0
bad() { echo "FAIL $1: $2"; fail=$((fail+1)); }
for n in dotted plain; do
  if ! "$B/rux" < "$D/$n.rux" > "$W/$n.rul" 2> "$W/$n.err"; then bad "$n" "rux: $(head -n 1 "$W/$n.err")"; continue; fi
  "$B/asm" < "$W/$n.rul" > "$W/$n.rl" && "$B/vfy" < "$W/$n.rl" > /dev/null 2> "$W/$n.err" || { bad "$n" "asm/vfy: $(head -n 1 "$W/$n.err")"; continue; }
  if ! "$B/rulc" --allow-unverified "$D/$n.rux" "$W/$n.exe" 2> "$W/$n.err"; then bad "$n" "rulc: $(head -n 1 "$W/$n.err")"; continue; fi
  "$W/$n.exe" > /dev/null 2>&1; code=$?
  if [ "$code" = 26 ]; then pass=$((pass+1)); else bad "$n" "exit code $code, want 26"; fi
done
ok=1
for n in link_lib link_app; do
  if ! "$B/rux" < "$D/$n.rux" > "$W/$n.rul" 2> "$W/$n.err"; then bad "$n" "rux: $(head -n 1 "$W/$n.err")"; ok=0; fi
done
if [ $ok = 1 ]; then
  if "$B/rul" link "$W/link_app.rul" "$W/link_lib.rul" -o "$W/linked.rl" --entry main > "$W/linkout" 2>&1 \
     && (cd "$W" && "$B/rul" run "$W/linked.rl" > "$W/runout" 2>&1) && grep -q "Output_i64=15" "$W/runout"; then
    pass=$((pass+1))
  else
    bad "link" "rul link/run: $(head -n 1 "$W/linkout" 2> /dev/null) $(head -n 1 "$W/runout" 2> /dev/null)"
  fi
fi
echo "dotted_region: pass=$pass fail=$fail"
[ "$fail" = 0 ]
