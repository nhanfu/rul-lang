#!/bin/sh
# selfhost/aarch64/gen.sh: join the parts of the AArch64 Linux backend into selfhost/aarch64.rul,
# then recompute the region footprints (effects.py) and the dense function ids (renumber.py).
set -e
D=$(cd "$(dirname "$0")" && pwd)
O="$D/../aarch64.rul"
cat "$D"/[0-9]_*.rul > "$O"
python3 "$D/effects.py" "$O"
python3 "$D/../renumber.py" "$O"
