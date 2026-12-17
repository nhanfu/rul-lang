#!/bin/bash
# selfhost/check_vfy.sh [mutants_per_image]: compare the Rul verifier (selfhost/build/vfy)
# with `rul check` (the Rust verifier, used only as the oracle: no Rust build needed).
# 1. every corpus .rul the Rul assembler can build: same verdict, same error text;
# 2. random mutants of every accepted image (vfy/mutate.py): same verdict, same error text.
# Images the Rul verifier reports as unsupported (exit 2) are counted apart.
R=$(cd "$(dirname "$0")/.." && pwd)
RUL=${RUL:-$R/target/release/rul}
S=$R/selfhost
VFY=${VFY:-$S/build/vfy}
ASM=${ASM:-$S/build/asm}
N=${1:-40}
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
same=0; diff=0; unsup=0; ok=()
cmp1() { # image label -> counts; prints DIFF lines
  local mine mrc rust rrc
  mine=$("$VFY" < "$1" 2>&1 >/dev/null); mrc=$?
  rust=$("$RUL" check "$1" 2>&1); rrc=$?
  rust=$(echo "$rust" | head -1 | sed 's/^Error: //')
  if [ $mrc = 2 ]; then unsup=$((unsup+1)); return 2; fi
  if [ $mrc = 0 ] && [ $rrc = 0 ]; then same=$((same+1)); return 0; fi
  if [ $mrc != 0 ] && [ $rrc != 0 ] && [ "$mine" = "$rust" ]; then same=$((same+1)); return 1; fi
  diff=$((diff+1)); echo "DIFF $2: rul-vfy=[$mine] rust=[$rust]"; return 1
}
i=0
for f in $(cd "$R" && find . -name '*.rul' -not -path './target/*' | sort); do
  i=$((i+1)); "$ASM" < "$R/$f" > "$T/c$i.rl" 2>/dev/null || continue
  cmp1 "$T/c$i.rl" "$f" && ok+=("$T/c$i.rl")
done
echo "corpus: same=$same diff=$diff unsupported=$unsup"
same=0; diff=0; unsup=0; s=0
for img in "${ok[@]}"; do
  for _ in $(seq 1 "$N"); do
    s=$((s+1)); python3 "$S/vfy/mutate.py" "$img" "$T/m.rl" $s
    cmp1 "$T/m.rl" "mutant $s of $img"
  done
done
echo "mutants: same=$same diff=$diff unsupported=$unsup"
