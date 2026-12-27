#!/bin/sh
# rux/check_rux.sh [TEST...]: check the Rux compiler (rux/build/rux) against rux/tests/rux.
#
# For every tests/rux/NAME.rux (not those with a NAME.skip file: design-only sources) (or the NAMEs given) it checks what exists:
#   NAME.ast   `rux --ast` output
#   NAME.rul   `rux` output text (unless NAME.hand exists: then the hand-written source, NAME.hand when it is not empty and NAME.rul otherwise, is assembled and only the .rl bytes are compared)
#   NAME.rl    the `.rl` bytes of `rux | asm` (with NAME.hand: the bytes of `asm < NAME.rul`)
#   NAME.link  line 1: another test whose .rux is compiled and linked with this one (`rul link`, entry main); line 2: text that `rul run` must print
#   NAME.module  the program is a link module: only `rul link` verifies it (standalone vfy rejects imports and a missing entry)
#   NAME.warn  the warning lines of a successful `rux` run (an empty file: none)
#   NAME.args  extra rux arguments (for example --target=any)
# A test that has a `use DIRECTORY.FILE` finds the module in tests/rux, in stdlib, in rux/rux or in the root of the repository (doc/design/rux-modules.md).
#   NAME.proved  the obligations of the program must be written and accepted by the proof kernel, and the program
#              compiled without the run-time index checks (--proved, as rulc does) must give NAME.out and NAME.code too
#   NAME.absent  texts, one on each line, that must not occur in the output of `rux`: functions of a module that the program does not reach
#   NAME.runargs  line 1: directory under rux/tests to run in, line 2: arguments of the compiled program
#   NAME.out   stdout of the compiled program, with NAME.in as stdin when it exists (and the exit code in NAME.code when it exists)
#   NAME.conv  path under rux/tests/conv (without .rul): stdout, stderr and exit code on empty stdin must equal golden/conv
#   NAME.gold  path of a rux/tests/x64 program: the compiled program must reproduce its stdout, stderr and exit code in golden/x64/cases.txt
#   NAME.verr  the stderr of `rulc NAME.rux out` (of `rulc NAME.rul out` when NAME.hand exists: a hand-written source) when the verifier or the x86-64 backend rejects the lowered program (the node mapped to its .rux line)
#   NAME.err   the stderr of a failing `rux` run (exit code 1, empty stdout); with NAME.nocheck present, `rux --no-check`
#              must succeed and `asm | vfy` of its output must reject the program
# and that every output of `rux` passes `vfy` (unless NAME.err exists).
# check_rux.sh --bless NAME...  writes NAME.ast (when present), NAME.rul and NAME.rl from the current compiler (review the diff!).
R=$(cd "$(dirname "$0")/.." && pwd)
B=$R/rux/build
T=$R/rux/tests/rux
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
pass=0; fail=0
rux() { "$B/rux" "$@" "--lib=$R/stdlib" "--lib=$R/rux/rux" "--lib=$R"; }
cd "$T" || exit 1
bad() { echo "FAIL $1: $2"; fail=$((fail+1)); }
bless=0
if [ "$1" = --bless ]; then bless=1; shift; fi
if [ $# -gt 0 ]; then names=$*; else names=$(cd "$T" && ls *.rux | sed 's/\.rux$//'); fi
if [ $bless = 0 ] && [ -z "$RUX_WORKER" ]; then
  i=0
  for n in $names; do i=$((i+1)); printf '%s\n%s\n' "$W/out.$i" "$n"; done \
    | RUX_WORKER=1 xargs -n 2 -P "${JOBS:-8}" sh -c 'sh "$0" "$2" > "$1" 2>&1' "$R/rux/check_rux.sh"
  i=0
  for n in $names; do
    i=$((i+1))
    grep -v '^rux tests: ' "$W/out.$i"
    set -- $(sed -n 's/^rux tests: pass=\([0-9]*\) fail=\([0-9]*\)$/\1 \2/p' "$W/out.$i")
    if [ $# = 2 ]; then pass=$((pass + $1)); fail=$((fail + $2)); else bad "$n" "the worker did not end"; fi
  done
  names=
fi
for n in $names; do
  src=$T/$n.rux
  [ -f "$T/$n.skip" ] && continue
  [ -f "$src" ] || { bad "$n" "missing $src"; continue; }
  ok=1
  if [ $bless = 1 ]; then
    [ -f "$T/$n.ast" ] && rux "$n.rux" --ast < "$src" > "$T/$n.ast"
    xa=; [ -f "$T/$n.args" ] && xa=$(cat "$T/$n.args"); rux "$n.rux" $xa < "$src" > "$T/$n.rul" && "$B/asm" < "$T/$n.rul" > "$T/$n.rl" && echo "blessed $n"
    continue
  fi
  if [ -f "$T/$n.ast" ]; then
    rux "$n.rux" --ast < "$src" > "$W/ast" 2> "$W/err"
    cmp -s "$W/ast" "$T/$n.ast" || { bad "$n" "ast differs"; ok=0; }
  fi
  if [ -f "$T/$n.verr" ]; then
    vs=$n.rux; [ -f "$T/$n.hand" ] && vs=$n.rul
    if (cd "$T" && "$B/rulc" "$vs" "$W/exe") 2> "$W/err"; then bad "$n" "rulc accepted a program that vfy must reject"; ok=0
    else cmp -s "$W/err" "$T/$n.verr" || { bad "$n" "verifier error text differs: $(head -n 1 "$W/err")"; ok=0; }; fi
    [ $ok = 1 ] && pass=$((pass+1))
    continue
  fi
  if [ -f "$T/$n.err" ]; then
    if rux "$n.rux" < "$src" > "$W/out" 2> "$W/err"; then bad "$n" "rux accepted a program that must fail"; ok=0
    else
      [ -s "$W/out" ] && { bad "$n" "stdout not empty on error"; ok=0; }
      cmp -s "$W/err" "$T/$n.err" || { bad "$n" "error text differs: $(head -n 1 "$W/err")"; ok=0; }
    fi
    if [ -f "$T/$n.nocheck" ]; then
      if rux "$n.rux" --no-check < "$src" > "$W/nc.rul" 2> "$W/err"; then
        if "$B/asm" < "$W/nc.rul" > "$W/nc.rl" 2> "$W/err" && "$B/vfy" < "$W/nc.rl" > /dev/null 2> "$W/err"; then
          bad "$n" "vfy accepts the --no-check output"; ok=0
        fi
      else bad "$n" "rux --no-check failed: $(head -n 1 "$W/err")"; ok=0; fi
    fi
    [ $ok = 1 ] && pass=$((pass+1))
    continue
  fi
  xargs=; [ -f "$T/$n.args" ] && xargs=$(cat "$T/$n.args")
  if ! rux "$n.rux" $xargs < "$src" > "$W/out.rul" 2> "$W/err"; then bad "$n" "rux failed: $(head -n 1 "$W/err")"; continue; fi
  if [ -f "$T/$n.warn" ]; then
    sed -n '/warning:/p' "$W/err" > "$W/warn"
    cmp -s "$W/warn" "$T/$n.warn" || { bad "$n" "warnings differ: $(head -n 1 "$W/warn")"; ok=0; }
  fi
  if [ -f "$T/$n.absent" ] && grep -nFf "$T/$n.absent" "$W/out.rul" > "$W/err"; then bad "$n" "the output has code that must be left out: $(head -n 1 "$W/err")"; ok=0; fi
  rm -f "$W/want.rl"   # W is shared by all tests: a golden of an earlier test must not carry over
  if [ -f "$T/$n.hand" ]; then
    hs=$T/$n.rul; [ -s "$T/$n.hand" ] && hs=$T/$n.hand
    "$B/asm" < "$hs" > "$W/want.rl" 2> /dev/null || { bad "$n" "hand-written $hs does not assemble"; continue; }
  else
    if [ -f "$T/$n.rul" ]; then cmp -s "$W/out.rul" "$T/$n.rul" || { bad "$n" "rul text differs"; ok=0; }; fi
    [ -f "$T/$n.rl" ] && cp "$T/$n.rl" "$W/want.rl"
  fi
  if ! "$B/asm" < "$W/out.rul" > "$W/got.rl" 2> "$W/err"; then bad "$n" "asm rejects the output: $(head -n 1 "$W/err")"; continue; fi
  if [ -f "$T/$n.module" ] && ! "$B/rul" check --module "$W/out.rul" > /dev/null 2> "$W/err"; then bad "$n" "rul check --module rejects the output: $(head -n 1 "$W/err")"; ok=0; fi
  if [ ! -f "$T/$n.module" ] && ! "$B/vfy" < "$W/got.rl" > /dev/null 2> "$W/err"; then bad "$n" "vfy rejects the output: $(head -n 1 "$W/err")"; ok=0; fi
  if [ -f "$W/want.rl" ]; then cmp -s "$W/got.rl" "$W/want.rl" || { bad "$n" ".rl bytes differ"; ok=0; }; fi
  if [ -f "$T/$n.out" ]; then
    "$B/x64" < "$W/got.rl" > "$W/exe" 2> "$W/err" && chmod +x "$W/exe" || { bad "$n" "x64 failed"; continue; }
    in=/dev/null; [ -f "$T/$n.in" ] && in=$T/$n.in
    if [ -f "$T/$n.runargs" ]; then
      rd=$(sed -n 1p "$T/$n.runargs"); ra=$(sed -n 2p "$T/$n.runargs")
      (cd "$R/rux/tests/$rd" && timeout 20 "$W/exe" $ra < "$in" > "$W/stdout" 2> /dev/null); code=$?
    else
      timeout 20 "$W/exe" < "$in" > "$W/stdout" 2> /dev/null; code=$?
    fi
    cmp -s "$W/stdout" "$T/$n.out" || { bad "$n" "program output differs"; ok=0; }
    if [ -f "$T/$n.code" ]; then [ "$code" = "$(cat "$T/$n.code")" ] || { bad "$n" "exit code $code"; ok=0; }; fi
  fi
  if [ -f "$T/$n.proved" ]; then
    if ! rux "$n.rux" --oblig < "$src" > "$W/obl" 2> "$W/err"; then bad "$n" "no obligations: $(head -n 1 "$W/err")"; ok=0
    elif ! "$B/oblig" < "$W/obl" > /dev/null 2> "$W/err"; then bad "$n" "the kernel refuses: $(head -n 2 "$W/err" | tr '\n' ' ')"; ok=0
    elif ! { rux "$n.rux" --proved < "$src" | "$B/asm" | "$B/vfy" | "$B/x64" > "$W/exe"; } 2> "$W/err"; then bad "$n" "the proved build fails: $(head -n 1 "$W/err")"; ok=0
    else
      chmod +x "$W/exe"
      timeout 20 "$W/exe" < "$in" > "$W/stdout" 2> /dev/null; code=$?
      cmp -s "$W/stdout" "$T/$n.out" || { bad "$n" "output of the proved build differs"; ok=0; }
      if [ -f "$T/$n.code" ]; then [ "$code" = "$(cat "$T/$n.code")" ] || { bad "$n" "exit code $code of the proved build"; ok=0; }; fi
    fi
  fi
  if [ -f "$T/$n.conv" ]; then
    rel=$(cat "$T/$n.conv"); G=$R/rux/golden/conv
    want=$(awk -v f="rux/tests/conv/$rel.rul" '$1 == f { print $3 }' "$G/cases.txt")
    "$B/vfy" < "$W/got.rl" > "$W/got.vrl" 2> /dev/null && "$B/x64" < "$W/got.vrl" > "$W/exe" 2> /dev/null && chmod +x "$W/exe" || { bad "$n" "vfy or x64 failed"; continue; }
    (cd "$W" && timeout 20 "$W/exe" < /dev/null > "$W/o" 2> "$W/e"); got=$?
    if [ "$got" != "$want" ] || ! cmp -s "$W/o" "$G/out/$rel.stdout" || ! cmp -s "$W/e" "$G/out/$rel.stderr"; then
      bad "$n" "golden $rel differs (exit $got, golden $want)"; ok=0
    fi
  fi
  if [ -f "$T/$n.link" ]; then
    lib=$(sed -n 1p "$T/$n.link"); want=$(sed -n 2p "$T/$n.link")
    if ! rux "$lib.rux" < "$T/$lib.rux" > "$W/lib.rul" 2> "$W/err"; then bad "$n" "rux failed on $lib: $(head -n 1 "$W/err")"; continue; fi
    if ! "$B/rul" link "$W/out.rul" "$W/lib.rul" -o "$W/linked.rl" --entry main > "$W/linkout" 2>&1; then bad "$n" "rul link failed: $(head -n 1 "$W/linkout")"; continue; fi
    (cd "$W" && "$B/rul" run "$W/linked.rl" > "$W/runout" 2>&1)
    grep -q "$want" "$W/runout" || { bad "$n" "linked program output differs (want $want)"; ok=0; }
  fi
  if [ -f "$T/$n.gold" ]; then
    rel=$(cat "$T/$n.gold"); stem=${rel%.rul}; G=$R/rux/golden/x64
    "$B/vfy" < "$W/got.rl" > "$W/got.vrl" 2> /dev/null && "$B/x64" < "$W/got.vrl" > "$W/exe" 2> /dev/null && chmod +x "$W/exe" || { bad "$n" "vfy or x64 failed"; continue; }
    rm -rf "$W/run" && mkdir "$W/run"
    sh "$R/rux/golden/mkarena.sh" "$W/run" > /dev/null 2>&1
    cases=0
    while read -r crel k want rest; do
      [ "$crel" = "$rel" ] || continue
      cases=$((cases+1))
      set -- $rest
      (cd "$W/run" && timeout 20 "$W/exe" "$@" < "$G/stdin.txt" > "$W/o" 2> "$W/e"); got=$?
      if [ "$got" != "$want" ] || ! cmp -s "$W/o" "$G/out/$stem/$k.stdout" || ! cmp -s "$W/e" "$G/out/$stem/$k.stderr"; then
        bad "$n" "golden case $k of $rel differs (exit $got, golden $want)"; ok=0
      fi
    done < "$G/cases.txt"
    [ $cases -gt 0 ] || { bad "$n" "no golden cases for $rel"; ok=0; }
  fi
  [ $ok = 1 ] && pass=$((pass+1))
done
echo "rux tests: pass=$pass fail=$fail"
[ $fail -eq 0 ]
