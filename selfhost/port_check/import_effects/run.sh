#!/bin/sh
# selfhost/port_check/import_effects/run.sh: an `import fn` with an effects clause must lower to the same
# func_region_effect proof line as the `export fn` it links with (rux put_import emitted none, so the linker assumed
# owned for every slot: a caller holding the region in `lease` got RUL-E048).
#   link_lib.rux exports lib::peek with effects(slot 0 leased->leased); link_app.rux imports it with the same clause
#   and calls it inside `lease`. Both lowerings must carry func_region_effect ... pre=leased post=leased; rul link
#   and rul run must then print Output_i64=7.
R=$(cd "$(dirname "$0")/../../.." && pwd)
B=$R/selfhost/build
D=$R/selfhost/port_check/import_effects
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
pass=0; fail=0
bad() { echo "FAIL $1: $2"; fail=$((fail+1)); }
ok=1
for n in link_lib link_app; do
  if ! "$B/rux" < "$D/$n.rux" > "$W/$n.rul" 2> "$W/$n.err"; then bad "$n" "rux: $(head -n 1 "$W/$n.err")"; ok=0; fi
done
if [ $ok = 1 ]; then
  want='func_region_effect func=lib::peek slot=0 pre=leased post=leased'
  if grep -qxF "$want" "$W/link_lib.rul" && grep -qxF "$want" "$W/link_app.rul"; then pass=$((pass+1)); else bad "lower" "no '$want' in both lowerings"; fi
  if "$B/rul" link "$W/link_app.rul" "$W/link_lib.rul" -o "$W/linked.rl" --entry main > "$W/linkout" 2>&1 \
     && (cd "$W" && "$B/rul" run "$W/linked.rl" > "$W/runout" 2>&1) && grep -q "Output_i64=7" "$W/runout"; then
    pass=$((pass+1))
  else
    bad "link" "rul link/run: $(head -n 1 "$W/linkout" 2> /dev/null) $(head -n 1 "$W/runout" 2> /dev/null)"
  fi
fi
echo "import_effects: pass=$pass fail=$fail"
[ "$fail" = 0 ]
