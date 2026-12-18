#!/bin/sh
# selfhost/golden/tier0/regen.sh: store the Rust Tier 0 results (`rul run --tier0`) of every
# program in selfhost/tests/wp-tier0 and selfhost/tests/tier0 as <name>.out (stdout, with the native timing removed
# from the scalar line) and <name>.exit (exit code). One-off tool: it needs the Rust `rul` binary.
set -eu
S=$(cd "$(dirname "$0")/../.." && pwd)
RUL=${RUL:-$S/../../rul-lang/target/release/rul}
G=$S/golden/tier0
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
for p in "$S"/tests/wp-tier0/*.rul "$S"/tests/tier0/*.rul; do
  n=$(basename "$p" .rul)
  # each program runs in an empty directory (the file programs create and remove files there)
  rm -rf "$W/run" && mkdir "$W/run"
  set +e
  (cd "$W/run" && env PATH=/usr/bin:/bin "$RUL" run --tier0 "$p" < /dev/null > "$G/$n.out.raw" 2> /dev/null)
  e=$?
  set -e
  sed 's/, Native ELF64 in [0-9.]* us)/)/' "$G/$n.out.raw" > "$G/$n.out"
  rm -f "$G/$n.out.raw"
  printf '%s\n' "$e" > "$G/$n.exit"
done
