#!/bin/sh
# rux/check_site.sh: the site (site/, doc/design/rux-site.md P1): built again it gives the committed index.html,
# host.js and demo modules, and every demo run through the host of the browser prints what it should.
R=$(cd "$(dirname "$0")/.." && pwd)
command -v node > /dev/null || { echo "check_site: no node"; exit 1; }
command -v python3 > /dev/null || { echo "check_site: no python3"; exit 1; }
[ -x "$R/rux/build/asm" ] || { echo "check_site: no rux/build (run rux/bootstrap.sh first)"; exit 2; }
T=$(mktemp -d) || exit 2
trap 'rm -rf "$T"' EXIT
python3 -I "$R/site/build.py" --out "$T" || exit 1
pass=0; fail=0
for f in index.html host.js wasm/divide.wasm wasm/month.wasm wasm/sort.wasm wasm/files.wasm; do
  if cmp -s "$T/$f" "$R/site/$f"; then pass=$((pass+1))
  else fail=$((fail+1)); echo "FAIL site/$f is not what site/build.py writes: run python3 -I site/build.py"; fi
done
demo() {
  got=$(printf '%s' "$3" | node "$R/rux/wasm/web/run_host.js" "$T/wasm/$1.wasm"; echo "[$?]")
  if [ "$got" = "$2[0]" ]; then pass=$((pass+1))
  else fail=$((fail+1)); echo "FAIL demo $1: $got"; fi
}
demo divide "14 " "100 7"
demo divide "?" "100 0"
demo month "1 1 1 2 2 2 3 3 3 4 4 4 " ""
demo sort "1 2 3 4 5 7 8 9 " ""
demo files "created; read back: notes.txt" ""
echo "site: pass=$pass fail=$fail"
[ $fail = 0 ]
