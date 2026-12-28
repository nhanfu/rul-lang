#!/bin/sh
# rux/check_ui.sh: packages/ui (learn-from-blood D, step U0): its layout against a second reading of the rules, and the
# screens of examples/checklist. Every program is built by rulc with the proof, the `cost` clauses of a frame included.
R=$(cd "$(dirname "$0")/.." && pwd)
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
fail=0
sh "$R/rux/check_libs.sh" ui || fail=1
if sh "$R/examples/checklist/build.sh" "$W/checklist" < /dev/null; then
  python3 -I "$R/examples/checklist/screen.py" "$W/checklist" || fail=1
else
  fail=1
fi
[ $fail -eq 0 ]
