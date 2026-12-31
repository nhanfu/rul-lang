#!/bin/sh
# Offline check of the sai examples: each tests/*.rux must match its .sp (sha256 header), keep the
# policy (cap STDIO only, no extern), build with the proof on and print its .expect output.
# No claude call and no pre-compiler build. A .rux whose .sp changed must fail.
set -u
TESTS=$(cd "$(dirname "$0")" && pwd)
SAI=$(cd "$TESTS/.." && pwd)
fails=0

for rux in "$TESTS"/*.rux; do
  if python3 "$SAI/spc.py" --check "$rux"; then :; else
    echo "FAIL check: $(basename "$rux")"; fails=$((fails + 1))
  fi
done

tmp=$(mktemp -d) || exit 1
trap 'rm -rf "$tmp"' EXIT
cp "$TESTS/digits.rux" "$TESTS/digits.sp" "$TESTS/digits.expect" "$tmp/"
echo "-- stale check: a changed spec" >> "$tmp/digits.sp"
if python3 "$SAI/spc.py" --check "$tmp/digits.rux" > "$tmp/out" 2>&1; then
  echo "FAIL stale: a .rux whose .sp changed was accepted"; fails=$((fails + 1))
elif grep -q "stale" "$tmp/out"; then
  echo "ok stale: a changed .sp is refused"
else
  echo "FAIL stale: refused for another reason"; cat "$tmp/out"; fails=$((fails + 1))
fi

if [ "$fails" -eq 0 ]; then echo "all sai checks pass"; exit 0; fi
echo "$fails sai check(s) failed"; exit 1
