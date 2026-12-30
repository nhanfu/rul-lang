#!/bin/sh
R=$(cd "$(dirname "$0")/.." && pwd)
B=$R/rux/build
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
one() {
  rel=${2#"$1"/}; t=$W/$(echo "$rel" | tr / _)
  if ! "$B/rux" "$rel" --module "--lib=$1" "--lib=$R/stdlib" < "$2" > /dev/null 2> "$t.err"; then echo "FAIL $rel: $(head -n 1 "$t.err")"
  elif ! "$B/rux" "$rel" --module --oblig "--lib=$1" "--lib=$R/stdlib" < "$2" > "$t.obl" 2> "$t.err"; then echo "FAIL $rel: no obligations: $(head -n 1 "$t.err")"
  elif ! "$B/oblig" < "$t.obl" > /dev/null 2> "$t.err"; then echo "FAIL $rel: the kernel refuses: $(head -n 2 "$t.err" | tr '\n' ' ')"
  else echo "ok $rel"; fi
}
if [ $# -eq 2 ]; then one "$1" "$2"; exit 0; fi
{ for f in "$R"/stdlib/*/*.rux; do printf '%s\0%s\0' "$R/stdlib" "$f"; done
  for f in "$R"/rux/rux/*/*.rux; do printf '%s\0%s\0' "$R/rux/rux" "$f"; done
  printf '%s\0%s\0' "$R" "$R/stdlib/json_tape.rux"
} | xargs -0 -n 2 -P "${JOBS:-$(($(nproc) / 2 + 1))}" "$0" > "$W/all"
grep '^FAIL' "$W/all" | sort
pass=$(grep -c '^ok' "$W/all"); fail=$(grep -c '^FAIL' "$W/all")
# ruxc checks a module with its parts, never a part alone (a part has no arenas of its own)
if "$B/ruxc" "$R/rux/tests/rux/pt_record.rux" "$W/pt" > /dev/null 2> "$W/pt.err"; then pass=$((pass + 1))
else echo "FAIL ruxc on a module with a part: $(head -n 1 "$W/pt.err")"; fail=$((fail + 1)); fi
echo "modules on their own: pass=$pass fail=$fail"
[ "$fail" -eq 0 ]
