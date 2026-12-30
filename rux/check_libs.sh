#!/bin/sh
# rux/check_libs.sh [NAME ...]: the library packages of learn-from-blood L (packages/decimal, ...). The tests of a
# package are the files packages/NAME/tests/*_test.rux, run by `rul test`; the test marked @proved (in
# NAME_proof_test.rux) also has the proof kernel accept the package. A test reaches its package as a dependency, so
# each file is copied to a folder of its own, beside a copy of the package and a rux.toml that is written here.
R=$(cd "$(dirname "$0")/.." && pwd)
B=$R/rux/build
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
pass=0; fail=0
names=$*
[ -n "$names" ] || names=$(cd "$R/packages" && for d in */; do [ -n "$(ls "${d}tests/"*_test.rux "${d}tests/check.py" 2> /dev/null)" ] && echo "${d%/}"; done)

# stage NAME DIR ENTRY: the copy of the package and the manifest of the program DIR/ENTRY
stage() {
  mkdir -p "$2/pkgs/$1"
  cp "$R/packages/$1/$1.rux" "$R/packages/$1/package.toml" "$2/pkgs/$1/"
  {
    printf 'name = "drive"\nversion = "0.1.0"\nentry = "%s"\n\n[dependencies.%s]\npath = "pkgs/%s"\n\n' "$3" "$1" "$1"
    printf '[permissions.root]\ncaps = ["STDIO", "DIVERGE"]\n\n[permissions.%s]\n' "$1"
    grep "^caps = " "$R/packages/$1/package.toml"
  } > "$2/rux.toml"
}

for n in $names; do
  ok=1
  if [ -f "$R/packages/$n/tests/check.py" ]; then
    P=$W/$n
    stage "$n" "$P" main.rux
    cp "$R/packages/$n/tests/drive.rux" "$P/main.rux"
    if ! (cd "$P" && "$B/rulc" main.rux drive) > /dev/null 2> "$P/err"; then
      echo "FAIL $n: not built: $(head -n 4 "$P/err")"; ok=0
    else
      python3 -I "$R/packages/$n/tests/check.py" "$P/drive" || ok=0
    fi
  else
    for f in "$R/packages/$n/tests/"*_test.rux; do
      t=${f##*/}; P=$W/$n-${t%.rux}
      stage "$n" "$P" "$t"
      cp "$f" "$P/$t"
      (cd "$P" && "$B/rul" test "$t") || ok=0
    done
  fi
  if [ $ok -eq 1 ]; then pass=$((pass+1)); else echo "FAIL $n"; fail=$((fail+1)); fi
done
echo "libs: pass=$pass fail=$fail"
[ $fail -eq 0 ]
