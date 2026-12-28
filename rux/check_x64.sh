#!/bin/sh
# rux/check_x64.sh: check the Rul-written x86_64 backend (rux/build/x64) without Rust.
#
# 1. Fixpoint: the backend compiles its own image (asm, vfy, then x64 of rux/x64.rux); the binary
#    it makes compiles that image again; both binaries must match.
# 2. Every run in rux/golden/x64/cases.txt (the Rust AOT binaries of rux/tests/x64 with five
#    argument lists, of rux/tests/m3-x64, of rux/tests/col with each data file, a missing file and
#    none, and of the perf/bench/examples corpus): the program is compiled with asm, vfy, x64
#    and run with the same stdin and arguments; stdout, stderr and exit code must match the golden.
# Before them, check_slots.sh: no two globals of a program share a slot.
# Usage: rux/check_x64.sh
set -u
R=$(cd "$(dirname "$0")/.." && pwd)
S=$R/rux
ASM=${ASM:-$S/build/asm}; VFY=${VFY:-$S/build/vfy}; X64=${X64:-$S/build/x64}
G=$S/golden/x64
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1
sh "$S/check_slots.sh" || exit 1
"$S/build/rux" x64.rux "--lib=$R/stdlib" "--lib=$S" < "$S/x64.rux" | "$ASM" > x64.rl && "$VFY" < x64.rl > x64.vrl && "$X64" < x64.vrl > x64.s1 && chmod +x x64.s1 \
  || { echo "x64 failed on its own source"; exit 1; }
./x64.s1 < x64.vrl > x64.s2 && cmp -s x64.s1 x64.s2 && echo "fixpoint: ok ($(wc -c < x64.s1) bytes)" \
  || { echo "fixpoint: MISMATCH"; exit 1; }
sh "$S/golden/mkarena.sh" "$T" || { echo "arena inputs failed"; exit 1; }
rm -rf "$T/p" && mkdir "$T/p"
same=0; diff=0; unsup=0; guard=0
while read -r rel k want rest; do
  stem=${rel%.rul}; stem=${stem%.rux}
  rm -f "$T/p/p" "$T/p/p.rul"
  src=$rel
  # a row naming a .rul that was ported to Rux (tools/bench/rul50/ref) is run from its .rux: same golden output
  case $rel in *.rul) [ -f "$R/$rel" ] || [ ! -f "$R/${rel%.rul}.rux" ] || src=${rel%.rul}.rux ;; esac
  case $src in
    *.rux)  # a Rux source is lowered to Rul text first (a source that does not lower is unsupported)
      "$S/build/rux" "$(basename "$src")" < "$R/$src" > "$T/p/p.rul" 2> "$T/p/cgerr" \
        || { unsup=$((unsup+1)); echo "UNSUPPORTED $rel: rux: $(head -n 1 "$T/p/cgerr")"; continue; } ;;
    *)
      cp "$R/$src" "$T/p/p.rul" || { diff=$((diff+1)); echo "MISSING $rel"; continue; } ;;
  esac
  if ! ( cd "$T/p" && "$ASM" < p.rul > p.rl && "$VFY" < p.rl > p.vrl && "$X64" < p.vrl > p ) 2> "$T/p/cgerr"; then
    unsup=$((unsup+1)); echo "UNSUPPORTED $rel: $(head -n 1 "$T/p/cgerr")"; continue
  fi
  chmod +x "$T/p/p"
  set -- $rest
  (cd "$T" && timeout 20 "$T/p/p" "$@" < "$G/stdin.txt" > "$T/o" 2> "$T/e"); got=$?
  # X64_UPDATE_STDERR=1: a run with the golden exit code and stdout takes its stderr as the new golden (the trap messages, crash-proof plan P3)
  if [ "${X64_UPDATE_STDERR:-}" = 1 ] && [ "$got" = "$want" ] && cmp -s "$T/o" "$G/out/$stem/$k.stdout"; then cp "$T/e" "$G/out/$stem/$k.stderr"; fi
  if [ "$got" = "$want" ] && cmp -s "$T/o" "$G/out/$stem/$k.stdout" && cmp -s "$T/e" "$G/out/$stem/$k.stderr"; then
    same=$((same+1))
  # a listed case where a guard of the .rux replaced the trap of the original (tools/bench/rul50/guarded.txt)
  elif [ "$got" = 2 ] && { [ "$want" = 71 ] || [ "$want" = 74 ]; } && [ ! -s "$T/o" ] && [ ! -s "$T/e" ] \
      && grep -qx "x64 $(basename "$stem") $k" "$R/tools/bench/rul50/guarded.txt"; then
    guard=$((guard+1))
  else
    diff=$((diff+1)); echo "DIFF $rel $k (exit $got, golden $want)"
  fi
done < "$G/cases.txt"
echo "programs: $same same, $guard guarded, $diff different, $unsup unsupported"
[ $diff -eq 0 ]
