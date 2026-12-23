#!/bin/bash
# bounded_mappings.sh: builds each bounded_*.rux and compares its value with NAME.expect. The value is the growth of the
# address space of the process (first field of /proc/self/statm, in pages) between N and 2N rounds: 0 means bounded.
R=$(cd "$(dirname "$0")/../../.." && pwd); B=$R/selfhost/build
D=$(cd "$(dirname "$0")" && pwd); W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
fail=0
for f in "$D"/bounded_*.rux; do
  n=$(basename "$f" .rux); o=$W/$n; val=; want=$(cat "$D/$n.expect")
  "$B/rux" < "$f" > "$o.rul" && "$B/asm" < "$o.rul" > "$o.rl" && "$B/vfy" < "$o.rl" > "$o.vrl" && "$B/x64" < "$o.vrl" > "$o.exe" \
    && chmod +x "$o.exe" && timeout 20 "$o.exe" > "$o.out" && val=$(od -An -td8 -N8 "$o.out" | tr -d ' ')
  if [ "$val" != "$want" ]; then verdict=FAIL; fail=1; elif [ "$val" = 0 ]; then verdict="PASS (bounded)"; else verdict="PASS (known open growth)"; fi
  echo "$n | growth=$val pages, expected $want | $verdict"
done
exit $fail
