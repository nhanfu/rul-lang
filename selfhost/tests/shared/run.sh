#!/bin/bash
# run.sh: builds each NAME.rux as a --shared library, makes the calls of NAME.calls through harness.c, and compares the
# output with NAME.out. The last line of NAME.out is the exit code of the host process. Exit 1 on any FAIL.
D=$(cd "$(dirname "$0")" && pwd); B=$(cd "$D/../.." && pwd)/build
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
cc -O0 -o "$W/harness" "$D/harness.c" -ldl || { echo "FAIL harness build"; exit 1; }
fail=0
for f in "$D"/*.rux; do
  n=$(basename "$f" .rux)
  if ! "$B/rulc" --shared --allow-unverified "$f" "$W/$n.so" 2> "$W/err"; then echo "$n | FAIL (does not build: $(head -n 1 "$W/err"))"; fail=1; continue; fi
  { timeout 10 "$W/harness" "$W/$n.so" < "$D/$n.calls"; echo "exit=$?"; } > "$W/out" 2> "$W/err"
  if cmp -s "$W/out" "$D/$n.out"; then echo "$n | PASS"; else echo "$n | FAIL"; diff "$W/out" "$D/$n.out"; fail=1; fi
done
exit $fail
