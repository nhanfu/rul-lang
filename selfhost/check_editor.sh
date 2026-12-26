#!/bin/sh
R=$(cd "$(dirname "$0")/.." && pwd)
T=$R/editors/tests
PARTS="words tokens"
export PYTHONDONTWRITEBYTECODE=1
part() {
  case $1 in
    words|tokens) python3 "$T/test_$1.py" ;;
    *) echo "check_editor: unknown part $1" >&2; return 2 ;;
  esac
}
if [ $# -gt 0 ]; then part "$@"; exit; fi
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
for p in $PARTS; do
  { part "$p" > "$W/$p" 2>&1 || echo "$p" > "$W/$p.bad"; } &
done
wait
for p in $PARTS; do cat "$W/$p"; done
if ls "$W"/*.bad > /dev/null 2>&1; then exit 1; fi
