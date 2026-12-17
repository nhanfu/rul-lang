#!/bin/sh
# selfhost/golden/m7/mkgold.sh: write the M7 goldens from the Rust oracle (`rul link --shared`,
# `rul build --shared --header`). Never regenerate from Rul output. Usage:
#   RUL=/path/to/rul sh selfhost/golden/m7/mkgold.sh
set -eu
G=$(cd "$(dirname "$0")" && pwd)
RUL=${RUL:?set RUL to the Rust oracle binary}
T=${TMPDIR:-/tmp}/mkgold.$$
mkdir -p "$T"
trap 'rm -rf "$T"' EXIT
cc -O0 -o "$T/harness" "$G/harness.c" -ldl
for src in "$G"/src/ex_*.rul; do
  n=$(basename "$src" .rul)
  "$RUL" link --shared "$src" -o "$G/$n.rl" < /dev/null
  "$RUL" build --shared --header "$G/$n.h" -o "$T/lib$n.so" "$G/$n.rl" < /dev/null
  "$T/harness" "$T/lib$n.so" < "$G/$n.calls" > "$G/$n.out"
  cp "$T/lib$n.so" "$T/keep_$n.so"
  readelf --dyn-syms -W "$T/lib$n.so" | awk '$4=="FUNC" && $5=="GLOBAL" {print $8}' | sort > "$G/$n.syms"
done
echo "goldens written in $G"
