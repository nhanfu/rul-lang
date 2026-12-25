#!/bin/sh
R=$(cd "$(dirname "$0")/.." && pwd)
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
pass=0; fail=0
if [ $# -gt 0 ]; then list=$*; else
  list="rux asm vfy x64 aarch64 hdr/hdr opt/opt tier0/tier0 tools/decompile/decompile tools/link/link wasm/wasm
    tests/rux/x64_files tests/rux/x64_files_nostdio tests/rux/x64_files_ro tests/rux/x64_files_wo
    tests/rux/decls tests/rux/loops tests/rux/port_vfy tests/rux/switch tests/rux/cmp"
fi
for s in $list; do
  if (cd "$R/selfhost/$(dirname "$s")" && "$R/selfhost/build/rulc" --allow-unverified "$(basename "$s").rux" "$W/exe") > /dev/null 2> "$W/err"; then
    pass=$((pass+1))
  else
    echo "FAIL $s: $(grep -v '^rulc:.*warning' "$W/err" | head -n 2 | tr '\n' ' ')"; fail=$((fail+1))
  fi
done
echo "rulc sources: pass=$pass fail=$fail"
[ $fail -eq 0 ]
