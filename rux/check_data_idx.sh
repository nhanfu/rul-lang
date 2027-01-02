#!/bin/sh
# rux/check_data_idx.sh: a read outside a `data` block stops with trap 71 in the proved build too (rul test builds these
# cases with every check, so it does not see what a proved program keeps).
R=$(cd "$(dirname "$0")/.." && pwd)
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
bad=0
for n in data_idx_high data_idx_low; do
  if ! "$R/rux/build/ruxc" "$R/rux/tests/rux/$n.rux" "$W/$n" > "$W/$n.log" 2>&1; then
    echo "FAIL $n does not build"; bad=1; continue
  fi
  "$W/$n" > /dev/null 2>&1
  rc=$?
  if [ "$rc" = 71 ]; then echo "PASS $n: proved build, trap 71"; else echo "FAIL $n: exit $rc, want 71"; bad=1; fi
done
exit $bad
