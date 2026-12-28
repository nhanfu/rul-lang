#!/bin/sh
# rux/check_m8.sh: runtime feature programs (sockets, channels, tasks, FFI) through the Rul toolchain
# (rux/build/asm, vfy, x64), without Rust. Each run of rux/golden/m8/cases.txt is compiled and run
# with the same argument list and stdin as the Rust oracle; stdout, stderr and exit code must match
# rux/golden/m8/out. Usage: rux/check_m8.sh
set -u
R=$(cd "$(dirname "$0")/.." && pwd)
S=$R/rux
ASM=${ASM:-$S/build/asm}; VFY=${VFY:-$S/build/vfy}; X64=${X64:-$S/build/x64}
G=$S/golden/m8
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
sh "$G/mkdata.sh" "$T" || exit 1
same=0; diff=0; unsup=0; guard=0
while read -r rel k want rest; do
  stem=${rel%.rul}
  # a row naming a .rul that was ported to Rux (tools/bench/rul50/ref) is run from its .rux: same golden output
  src=$rel
  case $rel in *.rul) [ -f "$R/$rel" ] || [ ! -f "$R/${rel%.rul}.rux" ] || src=${rel%.rul}.rux ;; esac
  case $src in
    *.rux) "$S/build/rux" "$(basename "$src")" < "$R/$src" > "$T/src.rul" 2> "$T/cgerr" \
             || { unsup=$((unsup+1)); echo "UNSUPPORTED $rel $k: rux: $(head -n 1 "$T/cgerr")"; continue; }
           in=$T/src.rul ;;
    *) in=$R/$src ;;
  esac
  if ! ( cd "$T" && "$ASM" < "$in" > p.rl && "$VFY" < p.rl > p.vrl && "$X64" < p.vrl > p ) 2> "$T/cgerr"; then
    unsup=$((unsup+1)); echo "UNSUPPORTED $rel $k: $(head -n 1 "$T/cgerr")"; continue
  fi
  chmod +x "$T/p"
  sin=$S/golden/x64/stdin.txt; args=""
  for a in $rest; do case $a in stdin=*) sin=$T/${a#stdin=} ;; *) args="$args $a" ;; esac; done
  set -- $args
  (cd "$T" && timeout 20 "$T/p" "$@" < "$sin" > "$T/o" 2> "$T/e"); got=$?
  if [ "$got" = "$want" ] && cmp -s "$T/o" "$G/out/$stem/$k.stdout" && cmp -s "$T/e" "$G/out/$stem/$k.stderr"; then
    same=$((same+1))
  # a listed case where a guard of the .rux replaced the trap of the original (tools/bench/rul50/guarded.txt)
  elif [ "$got" = 2 ] && { [ "$want" = 71 ] || [ "$want" = 74 ]; } && [ ! -s "$T/o" ] && [ ! -s "$T/e" ] \
      && grep -qx "m8 $(basename "$stem") $k" "$R/tools/bench/rul50/guarded.txt"; then
    guard=$((guard+1))
  else
    diff=$((diff+1)); echo "DIFF $rel $k (exit $got, golden $want)"
  fi
done < "$G/cases.txt"
echo "m8 programs: $same same, $guard guarded, $diff different, $unsup unsupported"
[ $diff -eq 0 ] && [ $unsup -eq 0 ]
