#!/bin/sh
# selfhost/golden/tools/decompile/regen.sh: rebuild the decompile goldens of selfhost/tools/check_tools.sh
# from the Rust oracle: `rul decompile <image>` (plain, stdout) and `rul decompile --compact <image>`
# (compact). The corpus is the same as check_tools.sh: every .rl under selfhost/golden/asm and
# selfhost/tests/wp-tools. Needs the Rust binary: RUL=/path/to/rul (default: <repo root>/target/release/rul).
# Only for refreshing goldens; check_tools.sh compares without rul.
set -u
G=$(cd "$(dirname "$0")" && pwd)
S=$(cd "$G/../../.." && pwd)
RUL=${RUL:-$S/../target/release/rul}
[ -x "$RUL" ] || { echo "regen: no Rust oracle at $RUL (set RUL=)"; exit 2; }
rm -rf "$G/plain" "$G/compact"
fail=0
corpus() {
  (cd "$S/golden/asm" && find . -name '*.rl' | sed 's|^\./||' | sort)
  (cd "$S/tests/wp-tools" && find . -name '*.rl' | sed 's|^\./|wp-tools/|' | sort)
}
corpus | while read -r name; do
  case $name in
    wp-tools/*) img=$S/tests/$name ;;
    *) img=$S/golden/asm/$name ;;
  esac
  mkdir -p "$G/plain/$(dirname "$name")" "$G/compact/$(dirname "$name")"
  "$RUL" decompile "$img" > "$G/plain/$name.out" 2>/dev/null < /dev/null || { echo "FAIL decompile $name"; exit 1; }
  "$RUL" decompile --compact "$img" > "$G/compact/$name.out" 2>/dev/null < /dev/null || { echo "FAIL decompile --compact $name"; exit 1; }
done || fail=1
echo "decompile: $(find "$G/plain" -name '*.out' | wc -l) plain goldens; $(find "$G/compact" -name '*.out' | wc -l) compact goldens"
exit $fail
