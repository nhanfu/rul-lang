#!/bin/sh
# selfhost/windows_run_ci.sh: CI job windows-run (windows-latest, bash shell). Runs the PE images
# built by linux_cross_ci.sh (directory $1, default ci-images) and compares stdout, stderr and exit
# code with selfhost/golden/aarch64/out (the same programs, the same results).
# Usage: sh selfhost/windows_run_ci.sh [imagedir]
set -u
R=$(cd "$(dirname "$0")/.." && pwd)
G=$R/selfhost/golden/aarch64/out
IN=${1:-ci-images}
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
bad=0; n=0
while read -r stem want; do
  n=$((n+1))
  cp "$IN/pe/$stem.exe" "$T/p.exe"
  (cd "$T" && timeout 20 ./p.exe < /dev/null > o 2> e); got=$?
  if [ "$got" = "$want" ] && cmp -s "$T/o" "$G/$stem.stdout" && cmp -s "$T/e" "$G/$stem.stderr"; then
    echo "same $stem"
  else
    bad=$((bad+1)); echo "DIFF $stem (exit $got, expected $want)"
  fi
done < "$IN/expected.txt"
echo "windows-run: $n programs, $bad failing"
[ "$bad" -eq 0 ]
