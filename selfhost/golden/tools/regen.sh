#!/bin/sh
# selfhost/golden/tools/regen.sh: rebuild the inspect and graph goldens of selfhost/tools/check_tools.sh
# from the Rust oracle (`rul inspect` and `rul graph --format json|dot|mermaid`). The corpus is the
# same as check_tools.sh: every .rl under selfhost/golden/asm and selfhost/tests/wp-tools.
# Needs the Rust binary: RUL=/path/to/rul (default: <repo root>/target/release/rul). Only for
# refreshing goldens; check_tools.sh compares without rul.
set -u
G=$(cd "$(dirname "$0")" && pwd)
S=$(cd "$G/../.." && pwd)
RUL=${RUL:-$S/../target/release/rul}
[ -x "$RUL" ] || { echo "regen: no Rust oracle at $RUL (set RUL=)"; exit 2; }
rm -rf "$G/inspect" "$G/graph"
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
  mkdir -p "$G/inspect/$(dirname "$name")" "$G/graph/json/$(dirname "$name")" \
    "$G/graph/dot/$(dirname "$name")" "$G/graph/mermaid/$(dirname "$name")"
  "$RUL" inspect "$img" > "$G/inspect/$name.out" 2>/dev/null < /dev/null || { echo "FAIL inspect $name"; exit 1; }
  for f in json dot mermaid; do
    "$RUL" graph --format "$f" "$img" > "$G/graph/$f/$name.out" 2>/dev/null < /dev/null || { echo "FAIL graph $f $name"; exit 1; }
  done
done || fail=1
echo "inspect: $(find "$G/inspect" -name '*.out' | wc -l) goldens; graph: $(find "$G/graph" -name '*.out' | wc -l) goldens"
exit $fail
