#!/bin/sh
# rux/check_libs.sh [NAME ...]: the library packages of learn-from-blood L (packages/decimal, ...). Each one has a
# driver packages/NAME/tests/drive.rux and a differential test packages/NAME/tests/check.py. The driver is built by
# rulc with the proof, the package included, and the test compares its answers with a reference.
R=$(cd "$(dirname "$0")/.." && pwd)
B=$R/rux/build
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
pass=0; fail=0
names=$*
[ -n "$names" ] || names=$(cd "$R/packages" && for d in */; do [ -f "${d}tests/check.py" ] && echo "${d%/}"; done)
for n in $names; do
  P=$W/$n
  mkdir -p "$P/pkgs/$n"
  cp "$R/packages/$n/$n.rux" "$R/packages/$n/package.toml" "$P/pkgs/$n/"
  cp "$R/packages/$n/tests/drive.rux" "$P/main.rux"
  {
    printf 'name = "drive"\nversion = "0.1.0"\nentry = "main.rux"\n\n[dependencies.%s]\npath = "pkgs/%s"\n\n' "$n" "$n"
    printf '[permissions.root]\ncaps = ["STDIO", "DIVERGE"]\n\n[permissions.%s]\n' "$n"
    grep "^caps = " "$R/packages/$n/package.toml"
  } > "$P/rux.toml"
  if ! (cd "$P" && "$B/rulc" main.rux drive) > /dev/null 2> "$P/err"; then
    echo "FAIL $n: not built: $(head -n 4 "$P/err")"; fail=$((fail+1)); continue
  fi
  if python3 -I "$R/packages/$n/tests/check.py" "$P/drive"; then pass=$((pass+1)); else echo "FAIL $n"; fail=$((fail+1)); fi
done
echo "libs: pass=$pass fail=$fail"
[ $fail -eq 0 ]
