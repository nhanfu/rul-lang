#!/bin/sh
R=$(cd "$(dirname "$0")/.." && pwd)
T=$R/tools/editors/tests
PARTS="words tokens scopes vscode diagnostics definition completion treesitter neovim extension"
export PYTHONDONTWRITEBYTECODE=1
packages() {
  if [ -f "$1/package-lock.json" ] && [ ! "$1/node_modules/.package-lock.json" -nt "$1/package-lock.json" ]; then
    (cd "$1" && npm ci --ignore-scripts --no-audit --no-fund > /dev/null)
  fi
}
treesitter_cli() {
  packages "$T" && if [ ! -x "$T/node_modules/tree-sitter-cli/tree-sitter" ]; then
    (cd "$T/node_modules/tree-sitter-cli" && node install.js > /dev/null)
  fi
}
part() {
  case $1 in
    words|tokens|vscode|diagnostics|definition|completion|neovim) python3 "$T/test_$1.py" ;;
    treesitter) shift; treesitter_cli && python3 "$T/test_treesitter.py" "$@" ;;
    scopes) packages "$T" && node "$T/scopes.mjs" ;;
    extension) packages "$R/tools/editors/vscode" && python3 "$T/test_extension.py" ;;
    --bless) packages "$T" && node "$T/scopes.mjs" "$@" ;;
    *) echo "check_editor: unknown part $1" >&2; return 2 ;;
  esac
}
if [ $# -gt 0 ]; then part "$@"; exit; fi
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
treesitter_cli
for p in $PARTS; do
  { part "$p" > "$W/$p" 2>&1 || echo "$p" > "$W/$p.bad"; } &
done
wait
for p in $PARTS; do cat "$W/$p"; done
if ls "$W"/*.bad > /dev/null 2>&1; then exit 1; fi
