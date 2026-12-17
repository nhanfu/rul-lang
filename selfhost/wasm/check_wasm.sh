#!/bin/sh
# selfhost/wasm/check_wasm.sh: compiles every selfhost/wasm/tests/*.rul with the wasm backend and runs it under node.
# w1_*.rul and w3_*.rul: the i64 result of `main` must equal the Output_i64 that `rul run` prints for the same program.
# every other program (w2_*, w3x_*, ...): stdout and exit code of the node run must equal those of the native binary from `rul build`.
# Usage: selfhost/wasm/check_wasm.sh   (RUL=path to the rul binary, NODE=path to node)
set -u
R=$(cd "$(dirname "$0")/../.." && pwd)
S=$R/selfhost/wasm
RUL=${RUL:-/home/nhanjs/projects/rul-lang/target/release/rul}
NODE=${NODE:-node}
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
mkdir "$T/backend" && cp "$S/wasm.rul" "$T/backend/wasm.rul" || { echo "no backend source"; exit 1; }
( cd "$T/backend" && "$RUL" build wasm.rul > build.log 2>&1 ) || { echo "backend build failed"; tail -n 3 "$T/backend/build.log"; exit 1; }
WASM=$T/backend/build/wasm
same=0; diff=0
for t in "$S"/tests/*.rul; do
  name=$(basename "$t" .rul)
  d=$T/$name; mkdir "$d" && cp "$t" "$d/p.rul" || exit 1
  # optional inputs: <name>.args (program arguments, one line) and <name>.stdin (standard input)
  A=$S/tests/$name.args; I=$S/tests/$name.stdin
  args=""; [ -f "$A" ] && args=$(cat "$A")
  stdin=/dev/null; [ -f "$I" ] && stdin=$I
  if ! ( cd "$d" && "$RUL" build p.rul > build.log 2>&1 ) || ! "$WASM" < "$d/build/p.rl" > "$d/p.wasm" 2> "$d/werr"; then
    diff=$((diff+1)); echo "FAIL $name: backend: $(head -n 1 "$d/werr" 2>/dev/null)"; continue
  fi
  case $name in
    w1_*|w3_*)
      want=$(cd "$d" && "$RUL" run p.rul 2>/dev/null | sed -n 's/.*Output_i64=\(-\?[0-9]*\).*/\1/p')
      got=$("$NODE" "$S/run.js" "$d/p.wasm" --result 2>"$d/nerr" | grep -a -o 'Output_i64=-\?[0-9]*' | sed 's/Output_i64=//')
      if [ -n "$want" ] && [ "$want" = "$got" ]; then same=$((same+1)); echo "ok   $name: $got"
      else diff=$((diff+1)); echo "DIFF $name: rul run=$want node=$got $(head -n 1 "$d/nerr")"; fi ;;
    *)
      ( cd "$d" && ./build/p $args < "$stdin" > native.out 2>/dev/null ); want=$?
      ( cd "$d" && "$NODE" "$S/run.js" "$d/p.wasm" -- $args < "$stdin" > "$d/node.out" 2> "$d/nerr" ); got=$?
      if [ "$want" = "$got" ] && cmp -s "$d/native.out" "$d/node.out"; then same=$((same+1)); echo "ok   $name: exit $got"
      else diff=$((diff+1)); echo "DIFF $name: native exit=$want node exit=$got"; fi ;;
  esac
done
echo "programs: $same same, $diff different"
[ $diff -eq 0 ]
