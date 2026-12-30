#!/bin/sh
# tools/bench/rul50/check_rul50.sh: differential check of the 50 RUL50 reference programs.
#
# Each RUL50-NN has a golden case and extra cases.
#   golden: the argument list and exit code of rux/golden/x64/cases.txt, stdin
#     rux/golden/x64/stdin.txt, arena inputs of rux/golden/mkarena.sh. The oracle is the
#     frozen Rust output (rux/golden/x64/out), or the .rul built now when the .rul is still there.
#   extra, arena programs (argument arena/a8.bin or arena/a16.bin): four other f64 inputs,
#     tools/bench/rul50/inputs/arena{8,16}_a0..a3.bin, as the argument.
#   extra, the other programs: sixteen stdin payloads tools/bench/rul50/inputs/e0..e15.bin (all at most 16
#     bytes, so a 16-byte input region accepts them; e8..e11 start with the bytes 0..3, which select
#     the arms of a switch).
#   The oracle of an extra case is the .rul built now when the .rul is still there, else the line
#   "NN key exit hex-of-stdout" in tools/bench/rul50/extra_oracle.txt (recorded with --record, from the .rul
#   built with rux/build/rulc before the .rul was removed; the Rust oracle is not run on these).
# A ported program (ref/RUL50-NN.rux present) is built with rux/build/rulc (rux, asm, vfy, x64)
# and must match its oracle on every case. A program that is still a .rul only (ref/RUL50-NN.rul, no
# .rux) is not expressed in Rux (its cause is in doc/design/port-rul50.md): counted unsupported.
# A program with neither file is different.
# A line "NN key removed" in extra_oracle.txt is a case that only expected a run-time check to stop the
# program (x86-64 code has no run-time checks); it is not run. RUL50-45 had no other kind of case.
#   check_rul50.sh --record         rewrites tools/bench/rul50/extra_oracle.txt from the .rul files.
#   check_rul50.sh [RUL50-NN ...]   only the named stems.
# Usage: tools/bench/rul50/check_rul50.sh   (needs rux/build from rux/bootstrap.sh; no Rust)
# tools/bench/rul50/guarded.txt lists the cases where the original traps (71, 74, 76) and the .rux tests its input
# and exits with 2 instead; they are counted apart, as guarded.
# Prints: cases: N same, G guarded, M different, K unsupported. Exit 1 when any case differs.
set -u
R=$(cd "$(dirname "$0")/../../.." && pwd)
RULC=${RULC:-$R/rux/build/rulc}
D=$R/tools/bench/rul50/ref
I=$R/tools/bench/rul50/inputs
G=$R/rux/golden/x64
X=$R/tools/bench/rul50/extra_oracle.txt
T=$(mktemp -d "${TMPDIR:-/tmp}/rul50.XXXXXX")
trap 'rm -rf "$T"' EXIT
sh "$R/rux/golden/mkarena.sh" "$T" > /dev/null 2>&1 || { echo "arena inputs failed"; exit 1; }
record=0
if [ "${1:-}" = --record ]; then record=1; shift; : > "$T/rec"; fi
same=0; diff=0; unsup=0; guard=0
guarded() { # key exit oracle-exit: a listed case where a guard replaced the trap of the original
  [ "$2" = 2 ] && { [ "$3" = 71 ] || [ "$3" = 74 ] || [ "$3" = 76 ]; } && [ ! -s "$T/o" ] && [ ! -s "$T/e" ] \
    && grep -qx "rul50 $stem $1" "$R/tools/bench/rul50/guarded.txt"
}
run() { # binary stdin-file args... -> sets GOT (exit code); stdout is in $T/o
  b=$1; s=$2; shift 2
  (cd "$T" && timeout 20 "$b" "$@" < "$s" > "$T/o" 2> "$T/e"); GOT=$?
}
hex() { od -An -v -tx1 "$1" | tr -d ' \n'; }
extra() { # key stdin-file args... : one extra case of $stem
  key=$1; sin=$2; shift 2
  run "$T/$stem.x" "$sin" "$@"; got=$GOT; hex "$T/o" > "$T/got.hex"
  if [ "$record" = 1 ]; then
    [ -f "$D/$stem.rul" ] || return 0
    run "$T/$stem.r" "$sin" "$@"; echo "$stem $key $GOT $(hex "$T/o")" >> "$T/rec"; return 0
  fi
  if [ -f "$D/$stem.rul" ]; then
    run "$T/$stem.r" "$sin" "$@"; oexit=$GOT; hex "$T/o" > "$T/want.hex"
  else
    line=$(grep -E "^$stem $key " "$X" | head -n 1)
    oexit=$(echo "$line" | cut -d' ' -f3); echo "$line" | cut -d' ' -f4 > "$T/want.hex"
    [ "$oexit" != removed ] || return 0
  fi
  if [ "$got" = "$oexit" ] && [ "$(cat "$T/got.hex")" = "$(cat "$T/want.hex")" ]; then same=$((same + 1))
  elif guarded "$key" "$got" "$oexit"; then guard=$((guard + 1))
  else diff=$((diff + 1)); echo "DIFF $stem $key (exit $got, oracle ${oexit:-none})"; fi
}
FILTER=" $* "   # optional: only the named stems
n=1
while [ "$n" -le 50 ]; do
  stem=$(printf 'RUL50-%02d' "$n"); n=$((n + 1))
  if [ "$FILTER" != "  " ]; then
    case "$FILTER" in *" $stem "*) ;; *) continue ;; esac
  fi
  [ "$stem" != RUL50-45 ] || continue   # each of its cases expected a run-time check to stop it
  row=$(grep -E "^tools/bench/rul50/ref/$stem\.ru[lx] 1 " "$G/cases.txt" | head -n 1)
  if [ -z "$row" ]; then diff=$((diff + 1)); echo "NOCASE $stem"; continue; fi
  set -- $row; want=$3; shift 3; args="$*"
  if [ ! -f "$D/$stem.rux" ]; then
    if [ -f "$D/$stem.rul" ]; then unsup=$((unsup + 1)); echo "UNSUPPORTED $stem.rul"
    else diff=$((diff + 1)); echo "MISSING $stem"; fi
    continue
  fi
  if ! "$RULC" --allow-unverified "$D/$stem.rux" "$T/$stem.x" > /dev/null 2> "$T/cerr"; then
    diff=$((diff + 1)); echo "BUILD $stem.rux: $(head -n 1 "$T/cerr")"; continue
  fi
  if [ -f "$D/$stem.rul" ]; then
    if ! "$RULC" "$D/$stem.rul" "$T/$stem.r" > /dev/null 2> "$T/rerr"; then
      diff=$((diff + 1)); echo "ORACLE $stem.rul does not build: $(head -n 1 "$T/rerr")"; continue
    fi
  fi
  # golden case
  run "$T/$stem.x" "$G/stdin.txt" $args; got=$GOT; cp "$T/o" "$T/got.out"
  if [ -f "$D/$stem.rul" ]; then
    run "$T/$stem.r" "$G/stdin.txt" $args; oexit=$GOT; cp "$T/o" "$T/want.out"
  else
    oexit=$want; cp "$G/out/tools/bench/rul50/ref/$stem/1.stdout" "$T/want.out"
  fi
  if [ "$got" = "$oexit" ] && cmp -s "$T/got.out" "$T/want.out"; then same=$((same + 1))
  elif guarded golden "$got" "$oexit"; then guard=$((guard + 1))
  else diff=$((diff + 1)); echo "DIFF $stem (exit $got, oracle $oexit)"; fi
  # extra cases
  ap=
  case $args in
    *arena/a16.bin*) ap=arena16 ;;
    *arena/*) ap=arena8 ;;
  esac
  if [ -n "$ap" ]; then
    for pl in a0 a1 a2 a3; do
      cp "$I/${ap}_$pl.bin" "$T/arena/x_${ap}_$pl.bin"
      extra "$pl" "$G/stdin.txt" "arena/x_${ap}_$pl.bin"
    done
  elif [ -z "$args" ]; then
    for pl in e0 e1 e2 e3 e4 e5 e6 e7 e8 e9 e10 e11 e12 e13 e14 e15; do
      extra "$pl" "$I/$pl.bin"
    done
  fi
done
if [ "$record" = 1 ]; then cp "$T/rec" "$X"; echo "recorded $(wc -l < "$X") extra cases in tools/bench/rul50/extra_oracle.txt"; exit 0; fi
echo "cases: $same same, $guard guarded, $diff different, $unsup unsupported"
[ "$diff" -eq 0 ]
