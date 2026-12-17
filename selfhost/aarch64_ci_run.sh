#!/bin/sh
# selfhost/aarch64_ci_run.sh DIR: run on an AArch64 Linux host (CI job aarch64-run). Runs each ELF from
# aarch64_ci.sh with empty stdin and compares stdout, stderr and exit code with golden/aarch64.
set -u
[ "$(uname -m)" = aarch64 ] || { echo "aarch64_ci_run: host is $(uname -m), need aarch64"; exit 1; }
R=$(cd "$(dirname "$0")/.." && pwd)
G=$R/selfhost/golden/aarch64
DIR=$1
case "$DIR" in /*) ;; *) DIR=$(pwd)/$DIR ;; esac
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
python3 -I "$G/mkarena.py" "$T" || { echo "arena inputs failed"; exit 1; }
same=0; diff=0
while read -r rel want args; do
  stem=$(basename "$rel" .rul)
  key=$stem
  if [ -n "$args" ]; then key=$stem.$(basename "$args" .bin); fi
  chmod +x "$DIR/$stem.elf"
  (cd "$T" && "$DIR/$stem.elf" $args < /dev/null > "$T/o" 2> "$T/e"); got=$?
  tol=$(awk -v s="$stem" '$1 == s { print $2 }' "$G/tolerance.txt" 2>/dev/null)
  if [ "$got" = "$want" ] && { cmp -s "$T/o" "$G/out/$key.stdout" || { [ -n "$tol" ] && python3 -I "$G/tolcmp.py" "$G/out/$key.stdout" "$T/o" "$tol"; }; } && cmp -s "$T/e" "$G/out/$key.stderr"; then
    same=$((same+1))
  else
    diff=$((diff+1)); echo "DIFF $stem $args (exit $got, golden $want)"
  fi
done < "$G/cases.txt"
echo "aarch64 behaviour: $same same, $diff different"
[ $diff -eq 0 ]
