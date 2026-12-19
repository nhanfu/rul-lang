#!/bin/sh
# selfhost/tests/m2-vfy/check_table.sh [FILE.rul ...]: verifier verdicts for the table proof rules
# (BrTableSpec, CallTable, BrTable, CallIndirect), without Rust.
# 1. mutants listed in expected.txt (Rust verdicts, see gen_cases.py): same verdict and error text.
# 2. each FILE.rul given: built to an image with selfhost/build/asm, then verified; the verdict must
#    equal the golden verdict of that file (selfhost/golden/vfy/corpus.txt, also for source-only
#    files, whose image is the same bytes the Rust packer would make).
# Exit 2 (unsupported) and assembler "unsupported directive" are counted apart. Passes with PATH=/usr/bin:/bin.
D=$(cd "$(dirname "$0")" && pwd)
R=$(cd "$D/../../.." && pwd)
VFY=${VFY:-$R/selfhost/build/vfy}
ASM=${ASM:-$R/selfhost/build/asm}
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
verdict() { # image -> V
  "$VFY" < "$1" > "$T/vout" 2> "$T/verr"; rc=$?
  case $rc in
    0) if cmp -s "$T/vout" "$1"; then V=accept; else V="copy differs"; fi ;;
    2) V=unsupported ;;
    *) V="reject: $(head -n 1 "$T/verr")" ;;
  esac
}
same=0; diff=0; unsup=0
while read -r rel want; do
  verdict "$D/$rel"
  if [ "$V" = "$want" ]; then same=$((same+1))
  elif [ "$V" = unsupported ]; then unsup=$((unsup+1))
  else echo "DIFF mutant $rel: rul-vfy=[$V] golden=[$want]"; diff=$((diff+1)); fi
done < "$D/expected.txt"
echo "mutants: same=$same diff=$diff unsupported=$unsup"
same=0; diff=0; unsup=0; none=0; asmu=0
for f in "$@"; do
  rel=${f#"$R"/}; rel=${rel#./}
  want=$(awk -v r="$rel" '$1 == r { $1 = ""; sub(/^ /, ""); sub(/ *$/, ""); print; exit }' "$R/selfhost/golden/vfy/corpus.txt")
  case $want in
    accept) want=accept ;;
    source-only*) want=${want#source-only }; want=${want# } ;;
    *) none=$((none+1)); echo "NOGOLD $rel"; continue ;;
  esac
  if ! "$ASM" < "$f" > "$T/img.rl" 2> "$T/aerr"; then
    if grep -q "unsupported directive" "$T/aerr"; then asmu=$((asmu+1)); continue; fi
    diff=$((diff+1)); echo "ASMFAIL $rel: $(head -n 1 "$T/aerr")"; continue
  fi
  verdict "$T/img.rl"
  if [ "$V" = "$want" ]; then same=$((same+1))
  elif [ "$V" = unsupported ]; then unsup=$((unsup+1))
  else echo "DIFF file $rel: rul-vfy=[$V] golden=[$want]"; diff=$((diff+1)); fi
done
[ $# -gt 0 ] && echo "files: same=$same diff=$diff unsupported=$unsup asm-unsupported=$asmu nogold=$none"
[ $diff -eq 0 ]
