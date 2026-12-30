#!/bin/sh
# build.sh FTLC_DIR OUT: FTLC_DIR holds the release (src, build/gen, build/stage2); it is copied to OUT, never
# written. Makes OUT/ftlc-base (the C++ fixed point), OUT/ftlc-rux (the Rux one), and ftlc-base-stats and
# ftlc-rux-stats. All four are built by FTLC_DIR/build/stage2 with the release flags (FTLC docs/build.md).
set -e
H=$(cd "$(dirname "$0")" && pwd)
R=$(cd "$H/../../.." && pwd)
S=$(cd "$1" && pwd)
mkdir -p "$2"
O=$(cd "$2" && pwd)
rm -rf "$O/ftlc"
cp -a "$S" "$O/ftlc"
mkdir -p "$O/ftlc/src/rux"
"$R/rux/build/ruxc" --shared --allow-unverified "$H/liveness.rux" "$O/liveness.so"
python3 -I "$H/embed.py" "$O/liveness.so" "$O/ftlc/src/rux/liveness_so.h"
cp "$H/glue.h" "$H/stats.h" "$O/ftlc/src/rux/"
python3 -I "$H/patch.py" "$O/ftlc"
cd "$O/ftlc"
memo=-DFTLC_RTMEMO_IMAGE=$(sha256sum build/gen/rtmemo.inc | cut -c1-64)
flags="-std=c++23 -O3 -Wall -Wextra -Wno-unused-parameter $memo -Isrc -Ibuild/gen"
for v in base rux base-stats rux-stats; do
  d=
  case $v in rux*) d=-DFTL_RUX_LIVENESS ;; esac
  case $v in *stats) d="$d -DFTL_LIVE_STATS" ;; esac
  FTLC_NOCACHE=1 "$S/build/stage2" $flags $d src/unity.cpp -static -o "$O/ftlc-$v"
done
