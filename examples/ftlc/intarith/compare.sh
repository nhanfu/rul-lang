#!/bin/sh
# Differential check of the Rux port of FTLC's intarith.h against the C++ original.
# Runs inside WSL (the Rux toolchain is Linux; on Windows: wsl.exe -e sh examples/ftlc/intarith/compare.sh SRC).
#   SRC: a checkout of https://github.com/rysana-os/ftlc (the directory that holds src/)
#   OUT: where the binaries go (default /tmp/ftlc-intarith)
# Prints both hashes, the times and the binary sizes; exits 1 when the two outputs differ.
set -eu
D=$(cd "$(dirname "$0")" && pwd)
R=$(cd "$D/../../.." && pwd)
SRC=${1:?usage: compare.sh FTLC_CHECKOUT}
OUT=${OUT:-/tmp/ftlc-intarith}
mkdir -p "$OUT"

"$R/rux/build/ruxc" --lib="$R/stdlib" "$D/intarith.rux" "$OUT/rux_intarith"
g++ -std=c++17 -O2 -I "$D/cpp/shim" -I "$SRC/src" "$D/cpp/harness.cpp" -o "$OUT/cpp_intarith"

now() { date +%s%N; }
t0=$(now); rux_out=$("$OUT/rux_intarith"); t1=$(now)
cpp_out=$("$OUT/cpp_intarith"); t2=$(now)

echo "rux : $rux_out  ($(( (t1 - t0) / 1000000 )) ms, $(wc -c < "$OUT/rux_intarith") bytes)"
echo "cpp : $cpp_out  ($(( (t2 - t1) / 1000000 )) ms, $(wc -c < "$OUT/cpp_intarith") bytes)"
if [ "$rux_out" = "$cpp_out" ]; then
  echo "SAME: the Rux port and FTLC int_op agree on 1000000 cases"
else
  echo "DIFFER" >&2
  exit 1
fi
