#!/bin/sh
# selfhost/golden/regen_platforms.sh: regenerate the structure goldens of the platform
# writers (M5 Mach-O, M6 PE) from the Rust oracle, target/release/rul. Local tool only: the
# CI scripts never run it, and the goldens are never taken from Rul output.
# Writes golden/aarch64-macos/<stem>.summary and golden/x86_64-windows/<stem>.summary, the
# summaries printed by selfhost/check_macho.py and selfhost/check_pe.py.
# Usage: selfhost/golden/regen_platforms.sh   (run from anywhere; needs target/release/rul)
set -eu
G=$(cd "$(dirname "$0")" && pwd)
R=$(cd "$G/../.." && pwd)
RUL=$R/target/release/rul
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
mkdir -p "$G/aarch64-macos" "$G/x86_64-windows"
while read -r rel _want args; do
  stem=$(basename "$rel" .rul)
  grep -q ArenaInput "$R/$rel" && continue   # arena programs need the Linux arena path (M5/M6 pending)
  cp "$R/$rel" "$T/$stem.rul"
  (cd "$T" && "$RUL" build --target aarch64-macos "$stem.rul" > /dev/null 2>&1 && \
    python3 -I "$R/selfhost/check_macho.py" summary "$T/build/$stem" > "$G/aarch64-macos/$stem.summary")
  rm -rf "$T/build"
  (cd "$T" && "$RUL" build --target x86_64-windows "$stem.rul" > /dev/null 2>&1 && \
    python3 -I "$R/selfhost/check_pe.py" summary "$T/build/$stem.exe" > "$G/x86_64-windows/$stem.summary")
  rm -rf "$T/build"
done < "$G/aarch64/cases.txt"
echo "regen_platforms: $(ls "$G/aarch64-macos" | wc -l) macOS and $(ls "$G/x86_64-windows" | wc -l) Windows summaries"
