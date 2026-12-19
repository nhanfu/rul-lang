#!/bin/sh
# selfhost/golden/wasm/regen.sh: record the expected results of selfhost/wasm/tests from the Rust oracle.
# w1_*, w3_*: <name>.result = the Output_i64 that `rul run` prints.
# every program: <name>.stdout and <name>.exit = stdout and exit code of the native binary from `rul build`
# (run with the program arguments and stdin of the test, if any). Never regenerate from the Rul output.
set -u
RUL=${RUL:-/home/nhanjs/projects/rul-lang/target/release/rul}
S=$(cd "$(dirname "$0")/../../wasm" && pwd)
G=$(cd "$(dirname "$0")" && pwd)
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
for t in "$S"/tests/*.rul; do
  name=$(basename "$t" .rul)
  d=$T/$name; mkdir "$d" && cp "$t" "$d/p.rul" || exit 1
  A=$S/tests/$name.args; I=$S/tests/$name.stdin
  args=""; [ -f "$A" ] && args=$(cat "$A")
  stdin=/dev/null; [ -f "$I" ] && stdin=$I
  ( cd "$d" && "$RUL" build p.rul > build.log 2>&1 ) || { echo "oracle build failed: $name"; exit 1; }
  case $name in
    w1_*|w3_*)
      ( cd "$d" && "$RUL" run p.rul < /dev/null 2>/dev/null ) | sed -n 's/.*Output_i64=\(-\?[0-9]*\).*/\1/p' > "$G/$name.result" ;;
  esac
  ( cd "$d" && ./build/p $args < "$stdin" > "$G/$name.stdout" 2>/dev/null ); echo $? > "$G/$name.exit"
done
echo "regen: $(ls "$G"/*.exit | wc -l) programs"
