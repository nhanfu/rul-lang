#!/bin/sh
PATH=$HOME/.elan/bin:$PATH
cd "$(dirname "$0")" || exit 1
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
lake build Proof RulSem > "$W/build" 2>&1 || { tail -n 20 "$W/build"; echo "arena theorems: the build fails"; exit 1; }
names="fixed_init fixed_step fixed_run fixed_disjoint fixed_partition fixed_in_block fixed_reads fixed_writes fixed_frame fixed_push_text fixed_drop_text fixed_clear_text fixed_copy_text fixed_swap_text two_holders_false"
names="$names seg_disjoint seg_partition seg_row_unique seg_init seg_step seg_run seg_in_block seg_writes seg_frame seg_push_text seg_largest seg_drop_text seg_clear_text seg_copy_text seg_swap_text"
names="$names slide_spec slide_up_false compact_below compact_read compact_text compact_free compact_alloc compact_in_block"
{ echo "import RulSem.Arena.Compact"; for n in $names; do echo "#print axioms RulSem.Arena.$n"; done; } > "$W/axioms.lean"
lake env lean "$W/axioms.lean" > "$W/out" 2>&1 || { cat "$W/out"; exit 1; }
cat "$W/out"
want=$(echo $names | wc -w)
got=$(grep -c "^'RulSem.Arena" "$W/out")
open=$(tr -d '\n' < "$W/out" | grep -o 'sorryAx' | wc -l)
other=$(tr -d '\n' < "$W/out" | grep -o 'ofReduceBool\|trustCompiler' | wc -l)
echo "arena theorems: named=$got of $want, open=$open, native=$other"
[ "$got" = "$want" ] && [ "$open" = 0 ] && [ "$other" = 0 ]
