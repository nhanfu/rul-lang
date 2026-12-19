#!/bin/sh
# selfhost/x64/gen.sh: retired. selfhost/x64.rul is the source of the x86_64 backend and is edited
# directly. The parts in this directory predate it (they lack later opcodes such as the f64 column
# and RegionMove code), so concatenating them would silently drop those features.
echo "x64/gen.sh: retired; edit selfhost/x64.rul directly" >&2
exit 1
