#!/bin/sh
PATH=$HOME/.elan/bin:$PATH
cd "$(dirname "$0")" || exit 1
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
lake build RulSem.Math > "$W/build" 2>&1 || { tail -n 20 "$W/build"; echo "math theorems: the build fails"; exit 1; }
if [ $# -gt 0 ]; then
  uses=$1
else
  uses=$W/uses.lean
  { echo "import RulSem.Math"; sed -n 's/^theorem \([^ ]*\) .*/#print axioms RulSem.Math.\1/p' RulSem/Math.lean; } > "$uses"
fi
lake env lean "$uses" > "$W/out" 2>&1 || { cat "$W/out"; echo "math theorems: a statement is not the expected one"; exit 1; }
want=$(grep -c '^#print axioms' "$uses")
got=$(grep -c "^'RulSem.Math" "$W/out")
open=$(grep -o 'sorryAx' "$W/out" | wc -l)
other=$(tr -d '\n' < "$W/out" | grep -o '\[[^]]*\]' | tr -d '[] ' | tr ',' '\n' | grep -vxc 'propext\|Classical.choice\|Quot.sound\|sorryAx')
echo "math theorems: named=$got of $want, open=$open, other axioms=$other"
[ "$want" -gt 0 ] && [ "$got" = "$want" ] && [ "$open" = 0 ] && [ "$other" = 0 ]
