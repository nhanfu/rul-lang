#!/bin/sh
# selfhost/golden/tier0-f64/regen.sh: store the Rust Tier 0 results (`rul run --tier0`) of every
# program in selfhost/tests/wp-tier0-f64 as <name>.out (stdout) and <name>.exit (exit code).
# An f64 result line is written as `[RUL RUN OK] Output_f64 (bits=0x<16 hex>)`: the decimal value
# is dropped (check_tier0_f64.sh compares bits, as the f64 decision in selfhost/PLAN.md says).
# One-off tool: it needs the Rust `rul` binary (RUL, default: the rul-lang build).
set -eu
S=$(cd "$(dirname "$0")/../.." && pwd)
RUL=${RUL:-$S/../../rul-lang/target/release/rul}
G=$S/golden/tier0-f64
for p in "$S"/tests/wp-tier0-f64/*.rul; do
  n=$(basename "$p" .rul)
  set +e
  env PATH=/usr/bin:/bin "$RUL" run --tier0 "$p" < /dev/null > "$G/$n.out.raw" 2> /dev/null
  e=$?
  set -e
  sed -e 's/, Native ELF64 in [0-9.]* us)/)/' \
      -e 's/^\[RUL RUN OK\] Output=[^ ]* (bits=\(0x[0-9a-f]*\))$/[RUL RUN OK] Output_f64 (bits=\1)/' \
      "$G/$n.out.raw" > "$G/$n.out"
  rm -f "$G/$n.out.raw"
  printf '%s\n' "$e" > "$G/$n.exit"
done
