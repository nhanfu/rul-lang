#!/bin/sh
# selfhost/macos_run_ci.sh: CI job macos-run (macos-latest). Runs the Mach-O images built by
# linux_cross_ci.sh (directory $1, default ci-images) and compares stdout, stderr and exit code
# with selfhost/golden/aarch64/out.
# Usage: sh selfhost/macos_run_ci.sh [imagedir]
set -u
R=$(cd "$(dirname "$0")/.." && pwd)
G=$R/selfhost/golden/aarch64/out
IN=${1:-ci-images}
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
bad=0; n=0
while read -r stem want; do
  n=$((n+1))
  cp "$IN/macho/$stem" "$T/p" && chmod +x "$T/p"
  (cd "$T" && perl -e 'alarm 20; exec @ARGV' ./p < /dev/null > o 2> e); got=$?
  if [ "$got" = "$want" ] && cmp -s "$T/o" "$G/$stem.stdout" && cmp -s "$T/e" "$G/$stem.stderr"; then
    echo "same $stem"
  else
    bad=$((bad+1)); echo "DIFF $stem (exit $got, expected $want)"
  fi
done < "$IN/expected.txt"
echo "macos-run: $n programs, $bad failing"
[ "$bad" -eq 0 ]
