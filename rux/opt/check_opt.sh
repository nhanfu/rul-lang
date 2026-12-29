#!/bin/sh
# rux/opt/check_opt.sh: check the optimizer (opt.rux, written in Rux) without Rust.
# Builds opt from opt.rux with rux/build (rux, asm, vfy, x64; run rux/bootstrap.sh first).
# Inputs: the 106 corpus images in golden/asm and the 5 pass tests in golden/opt/in.
# 1. byte check: the output must equal the frozen Rust output in golden/opt/out (0 different).
# 2. verifier: every output must be accepted by rux/build/vfy (exit 2 = unsupported, counted apart).
#    Two inputs are programs with an index outside a region, written to test that trap, so the verifier
#    refuses them before the optimizer runs, and the optimizer keeps the fault (EXPECT_REFUSED below).
#    They count as expected only when the input and the output are refused with the same error.
# 3. semantics: for each output the Rul backend can build, the optimized and the unoptimized
#    executable must print the same stdout and exit with the same code (stdin: golden/x64/stdin.txt).
# 4. JSON report: `OPT --json <label>` prints the `rul optimize --json` line of the same input
#    (golden/opt/json, from the Rust oracle). elapsed_ns is wall-clock and is removed on both sides.
# 5. lint report: `OPT --lint CC KC CT KT` prints the lint report of `rul_lint_and_optimize`
#    (golden/opt/lint, from the Rust oracle; the four compact_rul_format figures come from the golden).
#    lint_ns is wall-clock and is set to 0 on both sides.
# Usage: rux/opt/check_opt.sh   (OPT=path to an existing optimizer binary skips the build)
set -u
S=$(cd "$(dirname "$0")/.." && pwd)
B=$S/build
G=$S/golden/opt
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
if [ -z "${OPT:-}" ]; then
  (cd "$S/opt" && "$B/rux" opt "--lib=$S/../stdlib" < "$S/opt/opt.rux" > "$T/opt.rul") || { echo "check_opt: optimizer does not lower"; exit 1; }
  "$B/asm" < "$T/opt.rul" > "$T/opt.rl" || { echo "check_opt: asm failed"; exit 1; }
  "$B/vfy" < "$T/opt.rl" > "$T/opt.vrl" || { echo "check_opt: optimizer does not verify"; exit 1; }
  "$B/x64" < "$T/opt.vrl" > "$T/opt.bin" || { echo "check_opt: optimizer does not build"; exit 1; }
  chmod +x "$T/opt.bin"
  OPT=$T/opt.bin
fi
inputs=$( (cd "$S/golden/asm" && find . -name '*.rl' | sed 's|^\./||' | sort | sed 's|^|asm/|'; cd "$G/in" && ls *.rl | sed 's|^|in/|') )
# r05_bounds loads index 2 of 2 elements, w2_oob stores at index 4 of 4 elements
EXPECT_REFUSED=" asm/rux/tests/wp-tier0/r05_bounds.rl asm/rux/wasm/tests/w2_oob.rl "
verr() { # image: the first error of the verifier, without the node number (the optimizer removes nodes)
  "$B/vfy" < "$1" 2>&1 > /dev/null | head -n 1 | sed 's/node #[0-9]*/node/'
}
expected_refusal() { # rel input output
  case $EXPECT_REFUSED in *" $1 "*) ;; *) return 1 ;; esac
  e=$(verr "$2")
  case $e in *RegionIndexOutOfBounds*) [ "$e" = "$(verr "$3")" ] ;; *) return 1 ;; esac
}
vexp=0
same=0; diff=0; ofail=0; vok=0; vunsup=0; vrej=0; sem=0; semdiff=0; semskip=0
for rel in $inputs; do
  case $rel in
    asm/*) src=$S/golden/asm/${rel#asm/}; want=$G/out/corpus/${rel#asm/} ;;
    in/*) src=$G/$rel; want=$G/out/${rel#in/} ;;
  esac
  name=$(echo "$rel" | tr '/' '_')
  if ! timeout 120 "$OPT" < "$src" > "$T/$name.out" 2> "$T/$name.err"; then
    ofail=$((ofail+1)); echo "FAIL optimizer exit $? on $rel: $(head -c 200 "$T/$name.err")"; continue
  fi
  if cmp -s "$T/$name.out" "$want"; then same=$((same+1)); else diff=$((diff+1)); echo "DIFF $rel"; fi
  "$B/vfy" < "$T/$name.out" > /dev/null 2>&1; rc=$?
  case $rc in
    0) vok=$((vok+1)) ;;
    2) vunsup=$((vunsup+1)) ;;
    *) if expected_refusal "$rel" "$src" "$T/$name.out"; then vexp=$((vexp+1))
       else vrej=$((vrej+1)); echo "REJECT verifier on optimized $rel (exit $rc)"; fi ;;
  esac
  if [ $rc -eq 2 ] || [ $rc -eq 0 ]; then
    if "$B/x64" < "$src" > /dev/null 2>&1 && timeout 60 "$B/vfy" < "$src" > "$T/$name.vin" 2>/dev/null \
       && "$B/x64" < "$T/$name.vin" > "$T/$name.exe0" 2>/dev/null && chmod +x "$T/$name.exe0" \
       && "$B/x64" < "$T/$name.out" > "$T/$name.exe1" 2>/dev/null && chmod +x "$T/$name.exe1"; then
      timeout 20 "$T/$name.exe0" < "$S/golden/x64/stdin.txt" > "$T/$name.o0" 2>/dev/null; r0=$?
      timeout 20 "$T/$name.exe1" < "$S/golden/x64/stdin.txt" > "$T/$name.o1" 2>/dev/null; r1=$?
      sem=$((sem+1))
      if [ $r0 -eq $r1 ] && cmp -s "$T/$name.o0" "$T/$name.o1"; then :; else semdiff=$((semdiff+1)); echo "SEMANTIC DIFF $rel (exit $r0 vs $r1)"; fi
    else
      semskip=$((semskip+1))
    fi
  else
    semskip=$((semskip+1))
  fi
done
jsame=0; jdiff=0; jfail=0
for rel in $inputs; do
  case $rel in
    asm/*) src=$S/golden/asm/${rel#asm/}; label=$rel ;;
    in/*) src=$G/$rel; label=opt/$rel ;;
  esac
  name=$(echo "$rel" | tr '/' '_')
  if ! timeout 120 "$OPT" --json "$label" < "$src" > "$T/$name.jraw" 2> "$T/$name.jerr"; then
    jfail=$((jfail+1)); echo "FAIL json on $rel: $(head -c 200 "$T/$name.jerr")"; continue
  fi
  sed 's/,"elapsed_ns":[0-9]*//' "$T/$name.jraw" > "$T/$name.json"
  if cmp -s "$T/$name.json" "$S/golden/opt/json/$label.json"; then jsame=$((jsame+1)); else jdiff=$((jdiff+1)); echo "JSON DIFF $rel"; fi
done
lsame=0; ldiff=0; lfail=0
for rel in $inputs; do
  case $rel in
    asm/*) src=$S/golden/asm/${rel#asm/}; label=$rel ;;
    in/*) src=$G/$rel; label=opt/$rel ;;
  esac
  name=$(echo "$rel" | tr '/' '_')
  want=$G/lint/$label.json
  fig() { sed -n "s/.*\"$1\":\([0-9]*\).*/\1/p" "$want"; }
  if ! timeout 120 "$OPT" --lint "$(fig current_chars)" "$(fig compact_chars)" "$(fig current_est_tokens)" "$(fig compact_est_tokens)" \
       < "$src" > "$T/$name.lraw" 2> "$T/$name.lerr"; then
    lfail=$((lfail+1)); echo "FAIL lint on $rel: $(head -c 200 "$T/$name.lerr")"; continue
  fi
  { sed 's/"lint_ns":[0-9]*/"lint_ns":0/' "$T/$name.lraw"; echo; } > "$T/$name.lint"
  if cmp -s "$T/$name.lint" "$want"; then lsame=$((lsame+1)); else ldiff=$((ldiff+1)); echo "LINT DIFF $rel"; fi
done
echo "bytes: same=$same diff=$diff optimizer-fail=$ofail"
echo "verifier on output: accepted=$vok unsupported=$vunsup refused-as-expected=$vexp rejected=$vrej"
echo "semantics: compared=$sem different=$semdiff skipped=$semskip"
echo "json report: same=$jsame diff=$jdiff fail=$jfail"
echo "lint report: same=$lsame diff=$ldiff fail=$lfail"
[ $ldiff -eq 0 ] && [ $lfail -eq 0 ] && [ $diff -eq 0 ] && [ $ofail -eq 0 ] && [ $vrej -eq 0 ] && [ $vexp -eq 2 ] && [ $semdiff -eq 0 ] && [ $jdiff -eq 0 ] && [ $jfail -eq 0 ]
