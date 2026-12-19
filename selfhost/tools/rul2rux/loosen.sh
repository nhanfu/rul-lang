#!/bin/sh
# selfhost/tools/rul2rux/loosen.sh FILE.rux: add `@loose` to every `@id(N)` function that rux rejects, one at a time,
# until `rux` accepts the file. Rewrites FILE.rux in place. Needs build/rux.
S=$(cd "$(dirname "$0")/../.." && pwd)
F=$1
T=${TMPDIR:-/tmp}/loosen.$$
mkdir -p "$T"
while ! "$S/build/rux" "$(basename "$F")" < "$F" > "$T/out.rul" 2> "$T/err"; do
  l=$(sed -n 's/^[^:]*:\([0-9][0-9]*\):.*/\1/p' "$T/err" | head -1)
  f=$(awk -v L="$l" 'NR <= L && /^(entry )?fn .*@id\([0-9]+\)/ { s = NR } END { print s }' "$F")
  if [ -z "$l" ] || [ -z "$f" ] || sed -n "${f}p" "$F" | grep -q '@loose'; then
    cat "$T/err"; rm -rf "$T"; echo "loosen.sh: rux rejects $F"; exit 1
  fi
  sed "${f}s/ {\$/ @loose {/" "$F" > "$T/next" && cp "$T/next" "$F"
done
rm -rf "$T"
