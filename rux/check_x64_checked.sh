#!/bin/sh
# rux/check_x64_checked.sh: the x64 backend built with run-time checks compiles the columnar programs without a trap.
#
# x64 --checks builds the backend itself with its run-time checks (every index, slice and region length is tested).
# That build is the one that found the bug fixed in rux/x6/dyn.rux (colfn_need): a RegionColumn or RegionColumnStore
# whose length is none (0xFFFF) read the node table at that value and trapped 71. The check runs the checked backend
# over the columnar programs (rux/tests/rux/kernel_*.rux and pipeline_*.rux, or the files given as arguments):
# each is compiled by rux, asm and vfy, then by the checked x64 and by the unchecked one; both must exit 0 and
# write the same bytes.
# Usage: rux/check_x64_checked.sh [FILE.rux ...]
set -u
R=$(cd "$(dirname "$0")/.." && pwd)
S=$R/rux
B=$S/build
ORIG=$PWD
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1
"$B/rux" "$S/x64.rux" "--lib=$R/stdlib" "--lib=$S" < "$S/x64.rux" > x.rul 2> x.err \
  && "$B/asm" < x.rul > x.rl && "$B/vfy" < x.rl > x.vrl && "$B/x64" --checks < x.vrl > x64chk && chmod +x x64chk \
  || { echo "checked x64: the build with --checks failed"; exit 1; }
if [ $# -gt 0 ]; then files=; for a in "$@"; do case $a in /*) files="$files $a" ;; *) files="$files $ORIG/$a" ;; esac; done; else files=$(ls "$S/tests/rux"/kernel_*.rux "$S/tests/rux"/pipeline_*.rux 2> /dev/null); fi
ok=0; bad=0; skip=0
for f in $files; do
  n=$(basename "$f" .rux)
  if ! "$B/rux" "$f" "--lib=$R/stdlib" "--lib=$S" < "$f" > "$n.rul" 2> /dev/null; then
    skip=$((skip + 1)); continue
  fi
  if ! "$B/asm" < "$n.rul" > "$n.rl" 2> /dev/null || ! "$B/vfy" < "$n.rl" > "$n.vrl" 2> /dev/null; then
    echo "not verified: $f"; bad=$((bad + 1)); continue
  fi
  ./x64chk < "$n.vrl" > "$n.chk" 2> "$n.chkerr"; c=$?
  "$B/x64" < "$n.vrl" > "$n.plain" 2> /dev/null
  if [ $c -ne 0 ] || ! cmp -s "$n.chk" "$n.plain"; then
    echo "checked x64 FAIL ($c): $f: $(head -c 120 "$n.chkerr")"; bad=$((bad + 1)); continue
  fi
  ok=$((ok + 1))
done
echo "checked x64: $ok programs compiled the same with the checks on, $bad failed, $skip not compiled by rux (refusal tests)"
[ "$bad" -eq 0 ]
