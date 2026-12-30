#!/bin/sh
# rul rewrite [--check] FILE...: adds the `mut` marks the compiler warns about, in place (learn-from-blood M).
# --check changes nothing and exits 1 when a file needs it. A file the compiler refuses is left alone (exit 2).
# FILE is a program (`entry fn`), a module, or the file of a package; run it from the folder of the program, so
# that `use DIRECTORY.FILE` is found.
D=$(dirname "$(readlink -f "$0")")
check=
if [ "$1" = --check ]; then check=1; shift; fi
if [ $# = 0 ]; then echo "usage: rul rewrite [--check] FILE..." >&2; exit 2; fi
T=$(mktemp)
trap 'rm -f "$T"' EXIT
rc=0
for f in "$@"; do
  if [ ! -f "$f" ]; then echo "rul rewrite: no such file: $f" >&2; rc=2; continue; fi
  unit=
  if ! grep -q '^entry ' "$f"; then
    unit=--module
    [ ! -f "$(dirname "$f")/package.toml" ] || unit=--package
  fi
  if ! "$D/rux" "$f" $unit --add-mut "--lib=$D/../../stdlib" "--lib=$D/../rux" "--lib=$D/../.." --lib=. "--lib=$(dirname "$f")" < "$f" > "$T"; then
    rc=2
    continue
  fi
  cmp -s "$T" "$f" && continue
  if [ -n "$check" ]; then
    echo "needs mut: $f"
    [ $rc != 0 ] || rc=1
  else
    cat "$T" > "$f"
    echo "rewrote $f"
  fi
done
exit $rc
