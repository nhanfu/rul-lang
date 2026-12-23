#!/bin/sh
# selfhost/check_vfy.sh: check the Rul verifier (selfhost/build/vfy) against the frozen Rust verdicts in
# selfhost/golden/vfy, without Rust. 1. every corpus image that Rust builds (golden/asm/*.rl): accept, and
# the verifier copies it unchanged; 2. every golden mutant (golden/vfy/mutants): same verdict and error text.
# Source-only corpus entries have no image, so they are not checked. Exit 2 (unsupported) is counted apart. A mutant under shared/ is verified with --shared.
R=$(cd "$(dirname "$0")/.." && pwd)
VFY=${VFY:-$R/selfhost/build/vfy}
G=$R/selfhost/golden/vfy
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
verdict() { # image [flag] -> V: "accept", "reject: <first error line>", or "unsupported"
  "$VFY" $2 < "$1" > "$T/vout" 2> "$T/verr"; rc=$?
  case $rc in
    0) if cmp -s "$T/vout" "$1"; then V=accept; else V="copy differs"; fi ;;
    2) V=unsupported ;;
    *) V="reject: $(head -n 1 "$T/verr")" ;;
  esac
}
same=0; diff=0; unsup=0; src=0
while read -r rel want; do
  case $want in
    source-only*) src=$((src+1)); continue ;;
  esac
  verdict "$R/selfhost/golden/asm/${rel%.*}.rl"
  if [ "$V" = "$want" ]; then same=$((same+1))
  elif [ "$V" = unsupported ]; then unsup=$((unsup+1))
  else echo "DIFF corpus $rel: rul-vfy=[$V] golden=[$want]"; diff=$((diff+1)); fi
done < "$G/corpus.txt"
echo "corpus: same=$same diff=$diff unsupported=$unsup source-only=$src"
same=0; diff=0; unsup=0
while read -r rel want; do
  flag=
  case $rel in shared/*) flag=--shared ;; esac
  verdict "$G/mutants/$rel" $flag
  if [ "$V" = "$want" ]; then same=$((same+1))
  elif [ "$V" = unsupported ]; then unsup=$((unsup+1))
  else echo "DIFF mutant $rel: rul-vfy=[$V] golden=[$want]"; diff=$((diff+1)); fi
done < "$G/mutants.txt"
echo "mutants: same=$same diff=$diff unsupported=$unsup"
# the mutants of the Rux value types (rux-types W4): images made from rux output, verdicts from this verifier (no Rust reference)
same=0; diff=0; unsup=0
while read -r rel want; do
  verdict "$G/mutants/$rel"
  if [ "$V" = "$want" ]; then same=$((same+1))
  elif [ "$V" = unsupported ]; then unsup=$((unsup+1))
  else echo "DIFF rux-mutant $rel: rul-vfy=[$V] golden=[$want]"; diff=$((diff+1)); fi
done < "$G/mutants-rux.txt"
echo "rux mutants: same=$same diff=$diff unsupported=$unsup"
[ $diff -eq 0 ]
