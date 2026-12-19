#!/bin/sh
# selfhost/aarch64/gen.sh: join the parts of the AArch64 backend into selfhost/aarch64.rul (Linux ELF)
# and selfhost/aarch64_macos.rul (the same program with TARGET_DARWIN = 1: Mach-O 64, libSystem),
# then recompute the region footprints (effects.py) and the dense function ids (renumber.py).
set -e
D=$(cd "$(dirname "$0")" && pwd)
O="$D/../aarch64.rul"
M="$D/../aarch64_macos.rul"
cat "$D"/[0-9]_*.rul > "$O"
sed 's/^const TARGET_DARWIN = 0$/const TARGET_DARWIN = 1/' "$O" > "$M"
for f in "$O" "$M"; do
  python3 "$D/effects.py" "$f"
  python3 "$D/../renumber.py" "$f"
done
