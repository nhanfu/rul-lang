#!/bin/sh
# rux/tests/lines/run.sh: the rules of rux/check_lines.sh, on small trees without git.
R=$(cd "$(dirname "$0")/../../.." && pwd)
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
pass=0; fail=0
lines() { awk -v n="$2" 'BEGIN { for (i = 0; i < n; i++) print "# x" }' > "$1"; }
tree() { rm -rf "$W/t"; mkdir -p "$W/t/rux/proof" "$W/t/rux/tests"; : > "$W/t/rux/lines_exceptions.txt"; }
expect() { # expect NAME CODE PATTERN
  out=$(sh "$R/rux/check_lines.sh" "$W/t" 2>&1); code=$?
  if [ "$code" -eq "$2" ] && echo "$out" | grep -q -- "$3"; then pass=$((pass + 1)); echo "PASS $1"; else fail=$((fail + 1)); echo "FAIL $1: code $code: $out"; fi
}
tree; lines "$W/t/rux/a.rux" 2000; lines "$W/t/rux/proof/b.rux" 1500; lines "$W/t/rux/proof/oblig.rux" 4000
expect "files at their limits pass" 0 "fail=0"
tree; lines "$W/t/rux/a.rux" 2001
expect "a file of 2001 lines fails" 1 "rux/a.rux: 2001 lines, over the limit of 2000"
tree; lines "$W/t/rux/proof/b.rux" 1501
expect "a new file of rux/proof has 1500 lines at most" 1 "rux/proof/b.rux: 1501 lines, over the limit of 1500"
tree; lines "$W/t/rux/proof/oblig.rux" 4001
expect "the kernel has 4000 lines at most" 1 "rux/proof/oblig.rux: 4001 lines, over the limit of 4000"
tree; lines "$W/t/rux/a.rux" 3000; echo "rux/a.rux # split later" > "$W/t/rux/lines_exceptions.txt"
expect "a listed file may be longer" 0 "exceptions=1 fail=0"
tree; lines "$W/t/rux/a.rux" 1999; echo "rux/a.rux" > "$W/t/rux/lines_exceptions.txt"
expect "a listed file within the limit must leave the list" 1 "within its limit of 2000"
tree; echo "rux/gone.rux" > "$W/t/rux/lines_exceptions.txt"
expect "a listed file that is gone fails" 1 "no such .rux file"
echo "line limit rules: pass=$pass fail=$fail"
[ "$fail" -eq 0 ]
