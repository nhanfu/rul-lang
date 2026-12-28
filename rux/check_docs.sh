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
    cp -r "$R/tools/docs" "$W/t/tools/" && cp -r "$R/.agents/skills" "$W/t/.agents/"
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
mutant "a page over its budget fails" tools/docs/budget.tsv 's/\t36000$/\t100/'
echo "docs: pass=$pass fail=$fail"
[ $fail -eq 0 ]
