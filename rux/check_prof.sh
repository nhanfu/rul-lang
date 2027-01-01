#!/bin/sh
# rux/check_prof.sh: `rul prof` (N3 step A3). rux/tests/nodemap/hot_loop.rux is a program with one hot loop
# (the body `acc = acc + i % 7` is nearly all its time). `rul prof` runs it under perf record and groups the
# samples per .rux line through the node map of x64 --map: the body's line must be the first row of the table,
# the program's output must come through unchanged, and the table must hold samples.
# Usage: rux/check_prof.sh   (needs perf and rux/build/rul; prints `prof: ...` and exits 1 on a failure;
# without perf it runs nothing, says PENDING and exits 0, so check_all.sh still passes on a machine without it)
set -u
R=$(cd "$(dirname "$0")/.." && pwd)
SRC=$R/rux/tests/nodemap/hot_loop.rux
RUL=${RUL:-$R/rux/build/rul}
command -v perf > /dev/null 2>&1 || { echo "prof: PENDING (perf is not installed; nothing was run)"; exit 0; }
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
body=$(grep -n 'acc = acc + i % 7' "$SRC" | cut -d: -f1)
[ -n "$body" ] || { echo "prof: the loop body is not in $SRC"; exit 1; }
"$RUL" prof --top 6 "$SRC" > "$T/out" 2> "$T/err"; rc=$?
[ "$rc" = 0 ] || { echo "prof: rul prof exit $rc: $(head -n 1 "$T/err")"; exit 1; }
grep -qx '899999997' "$T/out" || { echo "prof: the program's output is not 899999997"; head -n 3 "$T/out"; exit 1; }
first=$(awk '$2 ~ /%$/ && $3 ~ /^[0-9]+$/ {print $3; exit}' "$T/out")
if [ "$first" != "$body" ]; then
  echo "prof: the first row is line '$first', the loop body is line $body"; sed -n '1,8p' "$T/out"; exit 1
fi
row=$(awk '$2 ~ /%$/ && $3 ~ /^[0-9]+$/ {print $1, $2; exit}' "$T/out")
echo "prof: ok, the loop body (line $body) is the first row: $row of the samples"
grep '^rul prof:' "$T/out" | sed 's/^/prof: /'
exit 0
