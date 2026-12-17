#!/bin/sh
# selfhost/tests/m2-gather-rc/check.sh: Rul verdicts (selfhost/build/asm, then selfhost/build/vfy) for
# the sources in src/, compared with the Rust verdicts in expected.txt (written by gen.sh). No Rust
# is run here. Exit 2 from the verifier is counted as "unsupported"; an assembler failure is a diff.
# Run with PATH=/usr/bin:/bin.
D=$(cd "$(dirname "$0")" && pwd)
R=$(cd "$D/../../.." && pwd)
ASM=${ASM:-$R/selfhost/build/asm}
VFY=${VFY:-$R/selfhost/build/vfy}
T=$(mktemp -d "${GOLDEN_TMP:-${TMPDIR:-/tmp}}/m2gatherchk.XXXXXX")
trap 'rm -rf "$T"' EXIT
same=0; diff=0; unsup=0
while read -r rel want; do
  s="$D/$rel"
  if ! "$ASM" < "$s" > "$T/img.rl" 2> "$T/aerr"; then
    echo "ASMFAIL $rel: $(head -n 1 "$T/aerr")"; diff=$((diff+1)); continue
  fi
  "$VFY" < "$T/img.rl" > "$T/vout" 2> "$T/verr"; rc=$?
  case $rc in
    0) if cmp -s "$T/vout" "$T/img.rl"; then V=accept; else V="copy differs"; fi ;;
    2) V=unsupported ;;
    *) V="reject: $(head -n 1 "$T/verr")" ;;
  esac
  if [ "$V" = "$want" ]; then same=$((same+1))
  elif [ "$V" = unsupported ]; then unsup=$((unsup+1))
  else echo "DIFF $rel: rul=[$V] rust=[$want]"; diff=$((diff+1)); fi
done < "$D/expected.txt"
echo "m2-gather-rc: same=$same diff=$diff unsupported=$unsup"
[ $diff -eq 0 ] && [ $unsup -eq 0 ]
