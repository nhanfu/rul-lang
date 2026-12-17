#!/bin/sh
# selfhost/aarch64_ci_run.sh DIR: run on an AArch64 Linux host (CI job aarch64-run). Runs each ELF from
# aarch64_ci.sh with empty stdin and compares stdout, stderr and exit code with golden/aarch64.
set -u
[ "$(uname -m)" = aarch64 ] || { echo "aarch64_ci_run: host is $(uname -m), need aarch64"; exit 1; }
R=$(cd "$(dirname "$0")/.." && pwd)
G=$R/selfhost/golden/aarch64
DIR=$1
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
same=0; diff=0
while read -r rel want; do
  stem=$(basename "$rel" .rul)
  chmod +x "$DIR/$stem.elf"
  "$DIR/$stem.elf" < /dev/null > "$T/o" 2> "$T/e"; got=$?
  if [ "$got" = "$want" ] && cmp -s "$T/o" "$G/out/$stem.stdout" && cmp -s "$T/e" "$G/out/$stem.stderr"; then
    same=$((same+1))
  else
    diff=$((diff+1)); echo "DIFF $stem (exit $got, golden $want)"
  fi
done < "$G/cases.txt"
echo "aarch64 behaviour: $same same, $diff different"
[ $diff -eq 0 ]
