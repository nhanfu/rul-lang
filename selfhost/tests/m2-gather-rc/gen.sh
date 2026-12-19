#!/bin/sh
# selfhost/tests/m2-gather-rc/gen.sh: writes expected.txt from the Rust oracle (target/release/rul),
# never from Rul. Each src/NAME.src is copied to a scratch NAME.rul and checked with `rul check`:
# exit 0 -> "accept"; otherwise "reject: <first error line>" (leading "Error: " removed), the same
# text selfhost/golden/vfy/corpus.txt keeps. The sources are stored as .src so that regen.sh (which
# enumerates every *.rul in the repo for the corpus and its mutation seeds) does not see them.
# Run: sh gen.sh   (needs target/release/rul; scratch under $GOLDEN_TMP or a mktemp directory)
D=$(cd "$(dirname "$0")" && pwd)
R=$(cd "$D/../../.." && pwd)
RUL=${RUL:-$R/target/release/rul}
T=$(mktemp -d "${GOLDEN_TMP:-${TMPDIR:-/tmp}}/m2gather.XXXXXX")
trap 'rm -rf "$T"' EXIT
: > "$T/expected.txt"
for s in "$D"/src/*.src; do
  b=$(basename "$s" .src)
  cp "$s" "$T/$b.rul"
  out=$(cd "$T" && "$RUL" check "$b.rul" 2>&1 </dev/null); rc=$?
  if [ $rc -eq 0 ]; then v=accept
  else v="reject: $(printf '%s\n' "$out" | head -n 1 | sed 's/^Error: //')"; fi
  echo "src/$b.src $v" >> "$T/expected.txt"
done
mv "$T/expected.txt" "$D/expected.txt"
cat "$D/expected.txt"
