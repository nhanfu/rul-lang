#!/bin/sh
# selfhost/check_asm.sh FILE...: assemble each .rul with the Rul assembler (selfhost/build/asm)
# and with the Rust `rul build` (or `rul inspect` where the Rust verifier rejects the file) and
# compare. Needs the Rust toolchain as the oracle; the bootstrap itself does not.
RUL=${RUL:-$(cd "$(dirname "$0")/.." && pwd)/target/release/rul}
ASM=${ASM:-$(cd "$(dirname "$0")" && pwd)/build/asm}
T=$(mktemp -d)
same=0; diff=0; fail=0
for f in "$@"; do
  b=$(basename "$f" .rul)
  cp "$f" "$T/$b.rul"
  if ! (cd "$T" && $RUL build "$b.rul" >/dev/null 2>&1); then
    # Rust build failed (often in the verifier): compare the unverified packing via `rul inspect`
    if ! $RUL inspect "$T/$b.rul" > "$T/$b.i1" 2>/dev/null; then
      if $ASM < "$f" > "$T/$b.out" 2>/dev/null; then echo "RUSTFAIL-ASMOK $f"; fail=$((fail+1)); else same=$((same+1)); fi
      continue
    fi
    if ! $ASM < "$f" > "$T/$b.out" 2>"$T/$b.err"; then echo "ASMFAIL $f: $(cat $T/$b.err)"; fail=$((fail+1)); continue; fi
    cp "$T/$b.out" "$T/$b.rl"; $RUL inspect "$T/$b.rl" > "$T/$b.i2" 2>&1
    if cmp -s "$T/$b.i1" "$T/$b.i2"; then same=$((same+1)); else echo "DIFF(inspect) $f"; diff=$((diff+1)); fi
    continue
  fi
  if ! $ASM < "$f" > "$T/$b.out" 2>"$T/$b.err"; then echo "ASMFAIL $f: $(cat $T/$b.err)"; fail=$((fail+1)); continue; fi
  if cmp -s "$T/$b.out" "$T/build/$b.rl"; then same=$((same+1)); else echo "DIFF $f"; diff=$((diff+1)); cp "$T/$b.out" "/tmp/diff_$b.out"; cp "$T/build/$b.rl" "/tmp/diff_$b.rl"; fi
done
echo "same=$same diff=$diff fail=$fail"
rm -rf "$T"
