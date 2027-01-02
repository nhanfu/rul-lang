#!/bin/sh
# rux/wasm/check_wasm.sh: compiles every rux/wasm/tests/*.rul with the wasm backend (wasm.rux,
# lowered by rux/build/rux and built by the selfhost toolchain, no Rust) and runs the module under node (run.js).
# Expected results are the frozen goldens in rux/golden/wasm (see golden/FROZEN.md):
# w1_*, w3_*: the i64 result of `main` (<name>.result, the Output_i64 that `rul run` prints);
# every program: stdout and exit code of the native binary from `rul build` (<name>.stdout, <name>.exit).
# A program with a <name>.refused golden must be refused by vfy with that line; the backend then gets
# the unverified image, so that its own run-time check is still compared.
# A program with a <name>.backend golden passes vfy, and the backend must refuse it with exactly that line (exit 2).
# A program the backend does not cover (`ERR unsupported opcode`, exit 2) is "not ported", not "different".
# Needs rux/build (rux/bootstrap.sh) and node. Usage: rux/wasm/check_wasm.sh
set -u
R=$(cd "$(dirname "$0")/../.." && pwd)
S=$R/rux/wasm
G=$R/rux/golden/wasm
B=$R/rux/build
NODE=${NODE:-node}
[ -x "$B/asm" ] || { echo "check_wasm: no $B/asm (run rux/bootstrap.sh first)"; exit 2; }
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
(cd "$S" && "$B/rux" wasm.rux "--lib=$R/stdlib" < "$S/wasm.rux" > "$T/be.rul") && "$B/asm" < "$T/be.rul" > "$T/be.rl" && \
  "$B/vfy" < "$T/be.rl" > "$T/be.vrl" && "$B/x64" < "$T/be.vrl" > "$T/wasmbe" && chmod +x "$T/wasmbe" \
  || { echo "backend build failed"; exit 1; }
same=0; diff=0; np=0; traps=0
for t in "$S"/tests/*.rul; do
  name=$(basename "$t" .rul)
  A=$S/tests/$name.args; I=$S/tests/$name.stdin
  args=""; [ -f "$A" ] && args=$(cat "$A")
  stdin=/dev/null; [ -f "$I" ] && stdin=$I
  d=$T/$name; mkdir "$d"
  if ! "$B/asm" < "$t" > "$d/p.rl" 2> "$d/err"; then
    diff=$((diff+1)); echo "DIFF $name: front end: $(head -n 1 "$d/err")"; continue
  fi
  "$B/vfy" < "$d/p.rl" > "$d/p.vrl" 2> "$d/err"; v=$?
  if [ -f "$G/$name.refused" ]; then
    if [ "$v" != 1 ] || [ "$(head -n 1 "$d/err")" != "$(cat "$G/$name.refused")" ]; then
      diff=$((diff+1)); echo "DIFF $name: vfy exit $v: $(head -n 1 "$d/err")"; continue
    fi
    cp "$d/p.rl" "$d/p.vrl"
  elif [ "$v" != 0 ]; then
    diff=$((diff+1)); echo "DIFF $name: front end: $(head -n 1 "$d/err")"; continue
  fi
  "$T/wasmbe" < "$d/p.vrl" > "$d/p.wasm" 2> "$d/werr"; bc=$?
  if [ -f "$G/$name.backend" ]; then
    if [ "$bc" = 2 ] && [ ! -s "$d/p.wasm" ] && cmp -s "$d/werr" "$G/$name.backend"; then same=$((same+1))
    else diff=$((diff+1)); echo "DIFF $name: the backend must refuse it, exit $bc: $(head -n 1 "$d/werr")"; fi
    continue
  fi
  if [ "$bc" = 2 ] && grep -q '^ERR unsupported' "$d/werr"; then
    np=$((np+1)); echo "NOTPORTED $name: $(head -n 1 "$d/werr")"; continue
  fi
  if [ "$bc" != 0 ]; then diff=$((diff+1)); echo "DIFF $name: backend exit $bc: $(head -n 1 "$d/werr")"; continue; fi
  case $name in
    w1_*|w3_*)
      got=$("$NODE" "$S/run.js" "$d/p.wasm" --result 2>"$d/nerr" | grep -a -o 'Output_i64=-\?[0-9]*' | sed 's/Output_i64=//')
      want=$(cat "$G/$name.result")
      if [ -n "$want" ] && [ "$want" = "$got" ]; then same=$((same+1))
      else diff=$((diff+1)); echo "DIFF $name: oracle=$want node=$got $(head -n 1 "$d/nerr")"; fi ;;
    *)
      (cd "$d" && "$NODE" "$S/run.js" p.wasm -- $args < "$stdin" > node.out 2> nerr); got=$?
      want=$(cat "$G/$name.exit")
      # a trap (70 to 77) says on stderr which one it is, with the line that the native binary writes when it
      # keeps the run-time checks (x64 --checks; without it x86-64 code has none)
      case $got in 7[0-7])
        "$B/x64" --checks < "$d/p.vrl" > "$d/native" && chmod +x "$d/native" && "$d/native" $args < "$stdin" > /dev/null 2> "$d/nat.err"
        if ! grep -q "^trap $got: " "$d/nerr" || ! cmp -s "$d/nat.err" "$d/nerr"; then
          diff=$((diff+1)); echo "DIFF $name: no line of trap $got: $(head -n 1 "$d/nerr")"; continue
        fi
        traps=$((traps+1)) ;;
      esac
      if [ "$want" = "$got" ] && cmp -s "$G/$name.stdout" "$d/node.out"; then same=$((same+1))
      else diff=$((diff+1)); echo "DIFF $name: oracle exit=$want node exit=$got"; continue; fi
      # the same module with the host of the browser (web/host.js); its files start empty
      mkdir "$d/web"
      (cd "$d/web" && "$NODE" "$S/web/run_host.js" ../p.wasm -- $args < "$stdin" > ../host.out 2> ../herr); got=$?
      if [ "$want" != "$got" ] || ! cmp -s "$G/$name.stdout" "$d/host.out"; then
        same=$((same-1)); diff=$((diff+1)); echo "DIFF $name: web host exit=$got, want $want $(head -n 1 "$d/herr")"
      fi ;;
  esac
done
# the front end itself as a wasm module: it must write the same text of itself as the native front end
(cd "$R/rux" && "$B/rux" rux.rux "--lib=$R/stdlib" < rux.rux > "$T/rux.rul" 2>/dev/null) && "$B/asm" < "$T/rux.rul" > "$T/rux.rl" \
  && "$B/vfy" < "$T/rux.rl" > "$T/rux.vrl" 2> "$T/err" && "$T/wasmbe" < "$T/rux.vrl" > "$T/rux.wasm" 2> "$T/err" \
  && (cd "$R/rux" && "$NODE" "$S/run.js" "$T/rux.wasm" -- rux.rux "--lib=$R/stdlib" < rux.rux > "$T/self.rul" 2>/dev/null) \
  && cmp -s "$T/rux.rul" "$T/self.rul" && same=$((same+1)) \
  || { diff=$((diff+1)); echo "DIFF rux.wasm: the front end as wasm: $(head -n 1 "$T/err" 2>/dev/null)"; }
echo "programs: $same same, $diff different, $np not ported; $traps traps with their line"
[ $diff -eq 0 ]
