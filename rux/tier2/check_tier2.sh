#!/bin/sh
# rux/tier2/check_tier2.sh: the Tier 2 columnar executor (rux/tier2/tier2.rux) against the
# stored Rust Tier 2 results (rux/golden/tier2/<name>.bits and .exit, from the oracle built with
# `rul run --tier2-bits`; see rux/golden/tier2/README.md). For every program in
# rux/golden/tier2/programs the image is assembled with the bootstrap assembler (not verified:
# the verifier has no arena support yet), run as `tier2 <arena file> < image`, and its stdout and
# exit code are compared. Needs only rux/build (run rux/bootstrap.sh first).
#
# Two more checks, both in Rul:
# - zone path vs plain path: a copy of tier2.rux and its modules (rux/tier2/t2) with the tile skip switched
#   off (one line of t2/tiles.rux, the test `base::gget(r_g, 4) == 1` before `let tti` becomes `2`, so no
#   tile is skipped) must give the same stdout and exit code as tier2.rux (the zone-map path) for every
#   program. The copy must differ by exactly that line.
# - the Rust FFI zone-map path (rul_embed_exec_tier2_1col) is not run here; it gives the plain path's
#   bits on the whole-column lane shape, guarded by the Rust test v13_tier2_zonemap_plain_parity_tests.
# - tolerance rows (golden/tier2/tolerance.txt, `<stem> <rel>`): the result of a listed program must be
#   within <rel> relative error of <name>.bits (tolbits.py), instead of bit-identical. Used for Ln and Exp
#   only (Rul's own routines, not glibc's); the exit code is still exact.
set -eu
S=$(cd "$(dirname "$0")/.." && pwd)
B=$S/build
G=$S/golden/tier2
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
"$B/ruxc" --allow-unverified "$S/tier2/tier2.rux" "$W/tier2"
mkdir -p "$W/noskip/t2"
cp "$S/tier2/tier2.rux" "$W/noskip/tier2.rux"
cp "$S"/tier2/t2/*.rux "$W/noskip/t2/"
sed '/^    if base::gget(r_g, 4) == 1 {$/{N;s/^    if base::gget(r_g, 4) == 1 {\n      let tti/    if base::gget(r_g, 4) == 2 {\n      let tti/}' "$S/tier2/t2/tiles.rux" > "$W/noskip/t2/tiles.rux"
if [ "$(diff -r "$S/tier2/t2" "$W/noskip/t2" | grep -c '^>')" != 1 ]; then
  echo "check_tier2: the tile-skip switch-off edit did not apply exactly once"; exit 1
fi
"$B/ruxc" --allow-unverified "$W/noskip/tier2.rux" "$W/tier2_plain"
same=0
tolc=0
nd=0
zsame=0
zd=0
for p in "$G"/programs/*.rul; do
  [ -f "$p" ] || continue
  n=$(basename "$p" .rul)
  if [ ! -f "$G/$n.exit" ] || [ ! -f "$G/$n.bits" ]; then
    echo "MISSING golden $n"; nd=$((nd + 1)); continue
  fi
  "$B/asm" < "$p" > "$W/p.rl"
  set +e
  "$W/tier2" "$G/arena/$n.bin" < "$W/p.rl" > "$W/out" 2> "$W/err"
  e=$?
  "$W/tier2_plain" "$G/arena/$n.bin" < "$W/p.rl" > "$W/pout" 2> "$W/perr"
  pe=$?
  set -e
  tol=$(awk -v s="$n" '$1 == s { print $2 }' "$G/tolerance.txt" 2>/dev/null)
  if cmp -s "$W/out" "$G/$n.bits" && [ "$e" = "$(cat "$G/$n.exit")" ]; then
    same=$((same + 1))
  elif [ -n "$tol" ] && [ "$e" = "$(cat "$G/$n.exit")" ] && python3 -I "$G/tolbits.py" "$G/$n.bits" "$W/out" "$tol"; then
    same=$((same + 1)); tolc=$((tolc + 1))
  else
    nd=$((nd + 1))
    echo "DIFF $n: exit $e (want $(cat "$G/$n.exit"))"
  fi
  if cmp -s "$W/out" "$W/pout" && [ "$e" = "$pe" ]; then
    zsame=$((zsame + 1))
  else
    zd=$((zd + 1))
    echo "ZONE DIFF $n: zone path exit $e, plain path exit $pe, bits $(cat "$W/out") vs $(cat "$W/pout")"
  fi
done
echo "check_tier2: $same same, $nd different"
echo "check_tier2 tolerance rows (within tol.txt, counted in same): $tolc"
echo "check_tier2 zone vs plain (Rux): $zsame same, $zd different"
[ "$nd" = 0 ] && [ "$zd" = 0 ]
