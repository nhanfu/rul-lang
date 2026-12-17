#!/bin/sh
# selfhost/x64/gen.sh: join the parts of the x86_64 backend into selfhost/x64.rul.
set -e
D=$(cd "$(dirname "$0")" && pwd)
cat "$D"/[0-9]_*.rul > "$D/../x64.rul"
