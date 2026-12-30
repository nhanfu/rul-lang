#!/bin/sh
# rux/check_rlerr.sh: check the `.rl` format errors of the Rul `rul` driver (rux/build/rul,
# built by bootstrap.sh) against the Rust `rul` oracle in golden/rlerr.txt: for every image that
# golden/reader rejects, the text of `rul check` (with the RUL-E0xx hint) and `rul check --json`, and the exit code.
# (`rul inspect` was removed in f2ee4b36, so its cases are gone too.) RUL=<a rul binary> regenerates the golden instead.
S=$(cd "$(dirname "$0")" && pwd)
G=$S/golden
CLI=${CLI:-$S/build/rul}
gen() { # $1 = rul binary
  cd "$G" && while read -r p rc sha; do
    [ "$rc" = 1 ] || continue
    for c in check "check --json"; do
      echo "== $c $p"
      # shellcheck disable=SC2086
      "$1" $c "$p" 2>&1; echo "exit $?"
    done
  done < reader/cases.txt
}
if [ -n "${RUL:-}" ]; then gen "$RUL" > "$G/rlerr.txt"; exit 0; fi
T=$(mktemp)
trap 'rm -f "$T"' EXIT
gen "$CLI" > "$T"
if cmp -s "$T" "$G/rlerr.txt"; then
  echo "rlerr: $(grep -c '^== ' "$T") same"
else
  diff "$G/rlerr.txt" "$T" | head -20; echo "rlerr: different"; exit 1
fi
