#!/bin/sh
# selfhost/check_windows_regions.sh: Windows x64 PE32+ images for programs with regions (M6).
# Same structure check as check_windows.sh, on golden/x86_64-windows-regions/cases.txt: each program
# is compiled with asm, vfy and the Windows variant of the backend (x64.rux with TARGET_WIN = 1),
# the image must pass check_pe.py verify, and its summary must equal the Rust oracle summary in
# golden/x86_64-windows-regions/<stem>.summary (regenerated from target/release/rul, never from Rul).
# Behaviour runs only on Windows (PENDING-CI elsewhere). Usage: selfhost/check_windows_regions.sh
set -u
R=$(cd "$(dirname "$0")/.." && pwd)
S=$R/selfhost
ASM=${ASM:-$S/build/asm}; VFY=${VFY:-$S/build/vfy}; X64=${X64:-$S/build/x64}
G=$S/golden/x86_64-windows-regions
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1
sed 's/^const TARGET_WIN = 0$/const TARGET_WIN = 1/' "$S/x64.rux" | "$S/build/rux" x64.rux > w.rul
"$ASM" < w.rul > w.rl && "$VFY" < w.rl > w.vrl && "$X64" < w.vrl > wpe && chmod +x wpe \
  || { echo "backend build failed"; exit 1; }
bad=0; ok=0
while read -r rel want; do
  stem=$(basename "$rel" .rul)
  if ! "$ASM" < "$S/$rel" > p.rl 2> p.err || ! "$VFY" < p.rl > p.vrl 2>> p.err || \
     ! ./wpe < p.vrl > p.exe 2>> p.err; then
    bad=$((bad+1)); echo "FAIL $rel: compile: $(head -n 1 p.err)"; continue
  fi
  if ! python3 -I "$S/check_pe.py" verify p.exe > v.out 2>&1; then
    bad=$((bad+1)); echo "FAIL $rel: $(head -n 1 v.out)"; continue
  fi
  if ! python3 -I "$S/check_pe.py" summary p.exe > s.out 2>&1 || \
     ! cmp -s s.out "$G/$stem.summary"; then
    bad=$((bad+1)); echo "FAIL $rel: structure differs from the Rust oracle"
    diff s.out "$G/$stem.summary" | head -n 8
    continue
  fi
  ok=$((ok+1)); echo "structure: $rel ok"
done < "$G/cases.txt"
echo "regions structure: $ok ok, $bad failing (execution: PENDING-CI off Windows)"
[ $bad -eq 0 ]
