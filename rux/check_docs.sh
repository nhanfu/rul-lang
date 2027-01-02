#!/bin/sh
# rux/check_docs.sh: the generated documents are current and within their byte budgets (tools/docs/gen.py), and the check
# does fail: on a copy of the tree with one message, one stdlib header or one budget changed.
R=$(cd "$(dirname "$0")/.." && pwd)
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
pass=0; fail=0
ok() { pass=$((pass+1)); echo "PASS $1"; }
bad() { fail=$((fail+1)); echo "FAIL $1"; }
if python3 -I "$R/tools/docs/gen.py" --check; then ok "the documents are current and within budget"; else bad "the documents are current and within budget"; fi
copy() {
  rm -rf "$W/t" && mkdir -p "$W/t/rux" "$W/t/doc" "$W/t/tools" "$W/t/.agents"
  cp "$R/rux/rux.rux" "$W/t/rux/" && cp -r "$R/rux/rx" "$W/t/rux/" && cp -r "$R/stdlib" "$W/t/" && cp -r "$R/doc/design" "$W/t/doc/" &&
    cp -r "$R/tools/docs" "$W/t/tools/" && cp -r "$R/.agents/skills" "$W/t/.agents/" && cp -r "$R/doc/guide" "$W/t/doc/" &&
    mkdir -p "$W/t/rux/cl" && cp "$R/rux/cl/guide.rux" "$W/t/rux/cl/"
}
mutant() { # name file sed-expression
  copy
  sed -i "$3" "$W/t/$2"
  if python3 -I "$R/tools/docs/gen.py" --check --root "$W/t" 2> /dev/null; then bad "$1"; else ok "$1"; fi
}
copy
if python3 -I "$R/tools/docs/gen.py" --check --root "$W/t"; then ok "the copy of the tree is current"; else bad "the copy of the tree is current"; fi
mutant "a changed message makes the diagnostics stale" rux/rx/linear.rux 's/a linear value is used after it was moved:/a moved value is used:/'
mutant "a changed header makes the stdlib page stale" stdlib/base64.rux 's/fn base64::encode_url(in_off: i64/fn base64::encode_url(from: i64/'
mutant "a changed card makes rul guide stale" doc/guide/test.md 's/A `test/One `test/'
mutant "a page over its budget fails" tools/docs/budget.tsv 's/\t[0-9][0-9]*$/\t100/'
# the Rux code of the cards builds (with the proof), and their tests pass
python3 -I - "$R/doc/guide" "$W" <<'PY'
import re, sys
from pathlib import Path
for card in sorted(Path(sys.argv[1]).glob("*.md")):
    for i, code in enumerate(re.findall(r"^```rux\n(.*?)^```", card.read_text(), re.M | re.S)):
        Path(sys.argv[2], f"card_{card.stem}_{i}.rux").write_text(code)
PY
for f in "$W"/card_*.rux; do
  n=$(basename "$f" .rux)
  if grep -q '^test "' "$f"; then
    if (cd "$W" && "$R/rux/build/rul" test "$n.rux") > "$W/card.out" 2>&1; then ok "$n passes its tests"; else bad "$n: $(head -n 3 "$W/card.out")"; fi
  else
    if (cd "$W" && "$R/rux/build/ruxc" "$n.rux" "$n.bin") > "$W/card.out" 2>&1; then ok "$n builds"; else bad "$n: $(head -n 3 "$W/card.out")"; fi
  fi
done
echo "docs: pass=$pass fail=$fail"
[ $fail -eq 0 ]
