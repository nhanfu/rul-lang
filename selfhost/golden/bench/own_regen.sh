#!/bin/sh
# selfhost/golden/bench/own_regen.sh: record the port's own goldens (own/<name>) for the cases in
# own.txt, whose Rust output measures the Rust engine (the default benchmark, --fuzz) and so has no
# byte-for-byte counterpart. The Rul rul-bench runs each case like check_bench.sh does (same
# scratch directory, RUL_BENCH_QUICK=1) and its stdout, normalized by ownnorm (times, bandwidths
# and speed-ups replaced by N), goes to own/<name>; stderr must be empty and the exit code 0.
# Usage: selfhost/golden/bench/own_regen.sh [path/to/rul-bench]
set -eu
D=$(cd "$(dirname "$0")" && pwd)
B=${1:-$D/../../build/rul-bench}
T=$(mktemp -d "${TMPDIR:-/tmp}/benchown.XXXXXX")
trap 'rm -rf "$T"' EXIT
. "$D/ownnorm.sh"
set -f
mkdir -p "$D/own"
while read -r name; do
  args=$(awk -v n="$name" '$1 == n { $1 = ""; print }' "$D/cases.txt")
  rm -rf "$T/w"; mkdir "$T/w"; (set +f; cp -p "$D"/fixtures/* "$T/w/")
  set -- $args
  (cd "$T/w" && RUL_BENCH_QUICK=1 "$B" "$@" > "$T/out" 2> "$T/err")
  [ ! -s "$T/err" ] || { echo "own_regen: $name wrote to stderr"; cat "$T/err"; exit 1; }
  ownnorm < "$T/out" > "$D/own/$name"
done < "$D/own.txt"
echo "recorded $(wc -l < "$D/own.txt") own cases from $B"
