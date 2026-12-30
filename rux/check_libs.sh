#!/bin/sh
# rux/check_libs.sh [NAME ...]: the library packages of learn-from-blood L (packages/decimal, ...). The tests of a
# package are the files packages/NAME/tests/*_test.rux, run by `rul test`; the test marked @proved (in
# NAME_proof_test.rux) also has the proof kernel accept the package. A test reaches its package as a dependency, so
# each file is copied to a folder of its own, beside a copy of the package and a rux.toml that is written here.
# A package with `cost` clauses (ui) cannot be in a test build, which is made without the proof: its tests run on a
# copy of the package without those lines (they add no code), and its proof is the program tests/NAME_proof.rux,
# which ruxc builds with the package as it is.
R=$(cd "$(dirname "$0")/.." && pwd)
B=$R/rux/build
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
pass=0; fail=0
names=$*
[ -n "$names" ] || names=$(cd "$R/packages" && for d in */; do [ -n "$(ls "${d}tests/"*_test.rux 2> /dev/null)" ] && echo "${d%/}"; done)

# stage NAME DIR ENTRY: DIR with the program ENTRY of the tests of NAME, a copy of the package and the manifest
stage() {
  mkdir -p "$2/pkgs/$1"
  cp "$R/packages/$1/$1.rux" "$R/packages/$1/package.toml" "$2/pkgs/$1/"
  cp "$R/packages/$1/tests/$3" "$2/$3"
  {
    printf 'name = "drive"\nversion = "0.1.0"\nentry = "%s"\n\n[dependencies.%s]\npath = "pkgs/%s"\n\n' "$3" "$1" "$1"
    printf '[permissions.root]\ncaps = ["STDIO", "DIVERGE"]\n\n[permissions.%s]\n' "$1"
    grep "^caps = " "$R/packages/$1/package.toml"
  } > "$2/rux.toml"
}

for n in $names; do
  ok=1
  found=0
  for f in "$R/packages/$n/tests/"*_test.rux; do
    [ -f "$f" ] || continue
    found=1
    t=${f##*/}; P=$W/$n-${t%.rux}
    stage "$n" "$P" "$t"
    sed -i '/^  cost [0-9][0-9]*$/d' "$P/pkgs/$n/$n.rux"
    (cd "$P" && "$B/rul" test "$t") || ok=0
  done
  [ $found -eq 1 ] || { echo "FAIL $n: no file $n/tests/*_test.rux"; ok=0; }
  if [ -f "$R/packages/$n/tests/${n}_proof.rux" ]; then
    P=$W/$n-proof
    stage "$n" "$P" "${n}_proof.rux"
    if ! (cd "$P" && "$B/ruxc" "${n}_proof.rux" proof) > /dev/null 2> "$P/err"; then
      echo "FAIL $n: not proved: $(head -n 4 "$P/err")"; ok=0
    elif ! "$P/proof" > /dev/null; then
      echo "FAIL $n: ${n}_proof.rux does not end with 0"; ok=0
    fi
  fi
  if [ $ok -eq 1 ]; then pass=$((pass+1)); else echo "FAIL $n"; fail=$((fail+1)); fi
done
echo "libs: pass=$pass fail=$fail"
[ $fail -eq 0 ]
