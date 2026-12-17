#!/bin/sh
# selfhost/tests/wp-verify/check_wp.sh [FILE.rul ...]: verifier verdicts for the WP-verify rules
# (ffi_meta, ChanDecl, TaskSpawn, socket and region-column opcodes), without Rust.
# Each FILE.rul given is assembled with selfhost/build/asm; each FILE.rl is an image built by the Rust
# oracle (img/, for source the selfhost assembler does not take yet, such as `chan`). Then selfhost/build/vfy.
# Its verdict must equal the verdict in expected.txt, keyed by the argument path (`rul check` of the same
# file, recorded with the Rust oracle): accept, or `reject: <first error line>`. Exit 2 (unsupported) is
# counted apart and is a failure. With no argument nothing is checked and the script fails.
D=$(cd "$(dirname "$0")" && pwd)
R=$(cd "$D/../../.." && pwd)
VFY=${VFY:-$R/selfhost/build/vfy}
ASM=${ASM:-$R/selfhost/build/asm}
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
[ $# -gt 0 ] || { echo "usage: check_wp.sh FILE.rul ..."; exit 1; }
same=0; diff=0; unsup=0
for f in "$@"; do
  rel=${f#"$R"/}; rel=${rel#./}
  want=$(awk -v r="$rel" '$1 == r { $1 = ""; sub(/^ /, ""); print; exit }' "$D/expected.txt")
  if [ -z "$want" ]; then echo "NOGOLD $rel"; diff=$((diff+1)); continue; fi
  case $f in
    *.rl) cp "$f" "$T/img.rl" ;;
    *) if ! "$ASM" < "$f" > "$T/img.rl" 2> "$T/aerr"; then
         echo "ASMFAIL $rel: $(head -n 1 "$T/aerr")"; diff=$((diff+1)); continue
       fi ;;
  esac
  "$VFY" < "$T/img.rl" > "$T/vout" 2> "$T/verr"; rc=$?
  case $rc in
    0) if cmp -s "$T/vout" "$T/img.rl"; then V=accept; else V="copy differs"; fi ;;
    2) V=unsupported ;;
    *) V="reject: $(head -n 1 "$T/verr")" ;;
  esac
  if [ "$V" = "$want" ]; then same=$((same+1))
  elif [ "$V" = unsupported ]; then unsup=$((unsup+1)); echo "UNSUP $rel: $(head -n 1 "$T/verr")"
  else echo "DIFF $rel: rul-vfy=[$V] oracle=[$want]"; diff=$((diff+1)); fi
done
echo "wp-verify: same=$same diff=$diff unsupported=$unsup"
[ $diff -eq 0 ] && [ $unsup -eq 0 ]
