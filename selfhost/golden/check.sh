#!/bin/sh
# selfhost/golden/check.sh [DIR]: compare-only, never runs rul. Without DIR verifies the golden sha256 manifests; with DIR, compares every golden file with DIR/<same path>.
G=$(cd "$(dirname "$0")" && pwd)
rc=0
if [ $# -eq 0 ]; then
  for s in asm vfy x64 reader; do (cd "$G/$s" && sha256sum -c SHA256SUMS >/dev/null) || { echo "integrity FAIL $s"; rc=1; }; done
  [ $rc -eq 0 ] && echo "integrity: ok"
else
  for s in asm vfy x64 reader; do
    for p in $(cd "$G/$s" && find . -type f ! -name SHA256SUMS | sort); do
      cmp -s "$G/$s/$p" "$1/$s/$p" || { echo "DIFF $s/${p#./}"; rc=1; }
    done
  done
  [ $rc -eq 0 ] && echo "compare: ok"
fi
exit $rc
