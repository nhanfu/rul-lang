#!/bin/sh
# examples/checklist/web/build.sh FOLDER: build the checklist for a browser. The program is proved and verified by
# rulc as for a terminal, lowered to WebAssembly by rux/wasm/wasm.rux, and put beside the page. Then:
#   python3 examples/checklist/web/serve.py FOLDER
H=$(cd "$(dirname "$0")" && pwd)
R=$(cd "$H/../../.." && pwd)
[ $# -eq 1 ] || { echo "usage: build.sh FOLDER" >&2; exit 64; }
mkdir -p "$1" || exit 1
out=$(cd "$1" && pwd)
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
"$R/rux/build/rulc" --no-kernel "$R/rux/wasm/wasm.rux" "$W/wasmbe" > "$W/log" 2>&1 || { cat "$W/log" >&2; exit 1; }
sh "$R/examples/checklist/build.sh" --ir "$W/checklist.vrl" || exit 1
"$W/wasmbe" < "$W/checklist.vrl" > "$out/app.wasm" || exit 1
cp "$H/index.html" "$H/host.js" "$H/worker.js" "$H/wasi.js" "$H/term.js" "$out/"
