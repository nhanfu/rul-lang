#!/bin/sh
R=$(cd "$(dirname "$0")/.." && pwd)
B=$R/rux/build
T=$R/rux/tests/package
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
RUX_OBLIG_CACHE=
export RUX_OBLIG_CACHE
one() {
  rm -f "$W/exe"
  (cd "$1" && "$B/ruxc" main.rux "$W/exe") > /dev/null 2> "$W/err"; code=$?
  if [ -f "$1/main.err" ]; then
    [ "$code" -ne 0 ] || { echo "FAIL $2: accepted, it must be refused"; return 1; }
    cmp -s "$W/err" "$1/main.err" || { echo "FAIL $2: another refusal: $(head -n 1 "$W/err")"; return 1; }
    [ ! -e "$W/exe" ] || { echo "FAIL $2: a refused program is written"; return 1; }
    return 0
  fi
  [ "$code" -eq 0 ] || { echo "FAIL $2: refused: $(head -n 1 "$W/err")"; return 1; }
  if [ -f "$1/main.warn" ]; then cp "$1/main.warn" "$W/warn"; else : > "$W/warn"; fi
  cmp -s "$W/err" "$W/warn" || { echo "FAIL $2: other warnings: $(head -n 1 "$W/err")"; return 1; }
  timeout 20 "$W/exe" < /dev/null > "$W/out" 2> /dev/null; code=$?
  cmp -s "$W/out" "$1/main.out" || { echo "FAIL $2: the output of the program differs"; return 1; }
  [ "$code" = "$(cat "$1/main.code")" ] || { echo "FAIL $2: exit code $code"; return 1; }
  # `ruxc --lock` writes the same bytes as the committed rux.lock (D-P124)
  if [ -f "$1/rux.lock" ]; then
    rm -rf "$W/lk"; cp -r "$1" "$W/lk"; rm "$W/lk/rux.lock"
    (cd "$W/lk" && "$B/ruxc" --lock main.rux) > /dev/null 2>&1 && cmp -s "$W/lk/rux.lock" "$1/rux.lock" \
      || { echo "FAIL $2: ruxc --lock does not write the rux.lock of the case"; return 1; }
  fi
}
if [ "$1" = --case ]; then one "$T/$2" "$2" && echo "ok $2"; exit 0; fi
if [ $# -gt 0 ]; then parts=$*; else parts=$(ls "$T"); fi
for p in $parts; do (cd "$T" && ls -d "$p"/*/); done | sed 's,/$,,' \
  | xargs -n 1 -P "${JOBS:-$(($(nproc) / 2 + 1))}" "$0" --case > "$W/all"
grep -v '^ok ' "$W/all" | sort
pass=0; fail=0
for p in $parts; do
  n=$(ls -d "$T/$p"/*/ | wc -l)
  if [ "$n" -gt 0 ] && [ "$(grep -c "^ok $p/" "$W/all")" -eq "$n" ]; then pass=$((pass+1)); echo "ok $p ($n)"; else fail=$((fail+1)); fi
done
echo "package rules: pass=$pass fail=$fail"
[ "$fail" -eq 0 ]
