#!/bin/sh
# rux/check_ui.sh: packages/ui (learn-from-blood D, step U0): its layout against a second reading of the rules, and the
# screens of examples/checklist, in a terminal and, when node is installed, as WebAssembly through the web page's host
# code (step U1). Every program is built by rulc with the proof, the `cost` clauses of a frame included.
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
NODE=${NODE:-node}
if command -v "$NODE" > /dev/null; then
  if sh "$R/examples/checklist/web/build.sh" "$W/web" < /dev/null; then
    python3 -I "$R/examples/checklist/screen.py" "$NODE" "$R/examples/checklist/web/headless.js" "$W/web/app.wasm" || fail=1
  else
    fail=1
  fi
else
  echo "check_ui: node is not installed, the web build is not checked"
fi
[ $fail -eq 0 ]
