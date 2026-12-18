#!/bin/sh
# selfhost/check_m7.sh: M7 part 1 (Linux x86_64 shared library, RLFX v1) against the Rust oracle
# goldens in selfhost/golden/m7. Per program: asm -> RLFX .rl (cmp), vfy (cmp), x64 ET_DYN .so
# (dynamic symbols equal the oracle's; the C harness output equals the oracle .so's output), hdr
# (C header, cmp). Error programs (src/err_*.rul) must be rejected by asm or vfy. Exit 1 on any FAIL.
set -u
S=$(cd "$(dirname "$0")" && pwd)
B=$S/build
G=$S/golden/m7
T=$(mktemp -d "${TMPDIR:-/tmp}/m7.XXXXXX")
trap 'rm -rf "$T"' EXIT
fails=0
ok() { echo "PASS $1"; }
bad() { echo "FAIL $1"; fails=$((fails + 1)); }
cc -O0 -o "$T/harness" "$G/harness.c" -ldl || { echo "FAIL harness build"; exit 1; }
for src in "$G"/src/ex_*.rul; do
  n=$(basename "$src" .rul)
  if "$B/asm" < "$src" > "$T/$n.rl" 2> "$T/$n.err" && cmp -s "$T/$n.rl" "$G/$n.rl"; then ok "asm $n .rl byte-equal"; else bad "asm $n .rl"; fi
  if "$B/vfy" --shared < "$G/$n.rl" > "$T/$n.v" 2> "$T/$n.err" && cmp -s "$T/$n.v" "$G/$n.rl"; then ok "vfy $n accepts RLFX image"; else bad "vfy $n"; fi
  if "$B/x64" --shared < "$G/$n.rl" > "$T/lib$n.so" 2> "$T/$n.err" && chmod +x "$T/lib$n.so"; then
    readelf --dyn-syms -W "$T/lib$n.so" 2>/dev/null | awk '$4=="FUNC" && $5=="GLOBAL" {print $8}' | sort > "$T/$n.syms"
    if cmp -s "$T/$n.syms" "$G/$n.syms"; then ok "E1 $n dynamic exports == oracle"; else bad "E1 $n dynamic exports"; fi
    if "$T/harness" "$T/lib$n.so" < "$G/$n.calls" > "$T/$n.out" 2> "$T/$n.err" && cmp -s "$T/$n.out" "$G/$n.out"; then
      ok "E2 $n harness output == oracle"
    else
      bad "E2 $n harness output"
    fi
  else
    bad "x64 $n"; bad "E1 $n dynamic exports"; bad "E2 $n harness output"
  fi
  if "$B/hdr" < "$G/$n.rl" > "$T/$n.h" 2> "$T/$n.err" && cmp -s "$T/$n.h" "$G/$n.h"; then ok "E3 $n header == oracle"; else bad "E3 $n header"; fi
done
for src in "$G"/src/err_*.rul; do
  n=$(basename "$src" .rul)
  if "$B/asm" < "$src" > "$T/$n.rl" 2> "$T/$n.err" && "$B/vfy" < "$T/$n.rl" > /dev/null 2>> "$T/$n.err"; then
    bad "$n should be rejected by asm or vfy"
  else
    ok "$n rejected (asm or vfy)"
  fi
done
[ "$fails" -eq 0 ] && echo "m7: all checks PASS" || echo "m7: $fails FAIL"
[ "$fails" -eq 0 ]
