#!/bin/sh
# rux/check_rux.sh [--bless] [NAME...]: the tests of rux/tests/rux. Since step S4 of doc/design/rux-test.md each of them is
# a case of `rul test`, with its expected results in a `# case` block at the end of NAME.rux (rux/cl/rcase.rux); this
# script runs them with `rul test` and prints what failed, so that its callers keep working. It goes away in step S7.
R=$(cd "$(dirname "$0")/.." && pwd)
cd "$R" || exit 2
b=
if [ "$1" = --bless ]; then b=--bless; shift; fi
if [ $# -gt 0 ]; then set -- $(for n in "$@"; do echo "rux/tests/rux/$n.rux"; done); else set -- rux/tests/rux; fi
W=$(mktemp)
trap 'rm -f "$W"' EXIT
rux/build/rul test $b "$@" > "$W" 2>&1
code=$?
grep -v '^  ok ' "$W" | grep -B1 -A8 '^  FAIL' | grep -v '^--$'
tail -n 1 "$W"
exit $code
