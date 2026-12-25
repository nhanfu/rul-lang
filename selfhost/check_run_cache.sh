#!/bin/bash
R=$(cd "$(dirname "$0")/.." && pwd)
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
pass=0; fail=0
ok() { pass=$((pass+1)); }
bad() { echo "FAIL $1"; fail=$((fail+1)); }
export RUX_GATE_CACHE=$W/cache N=$W/runs
. "$R/selfhost/run_cache.sh"

runs() { wc -l < "$N"; }
prog() { printf '#!/bin/sh\necho run >> "$N"\n%s\n' "$1" > "$W/bin"; chmod +x "$W/bin"; : > "$N"; }
expect() {
  cached_run "$W/bin" "$W/in" "$W/out" 2> "$W/err"
  local code=$?
  [ $code = "$2" ] || { bad "$1: exit $code, not $2"; return; }
  [ "$(runs)" = "$3" ] || { bad "$1: $(runs) runs, not $3"; return; }
  ok
}
same() { cmp -s "$W/out" "$1" && ok || bad "$2"; }

printf 'a\0b\n\n' > "$W/in"
prog 'cat; printf "tail\0"'
expect "first run" 0 1
cp "$W/out" "$W/first"
rm "$W/out"
expect "unchanged" 0 1
same "$W/first" "a hit gives other bytes"
printf 'c\n' >> "$W/in"
expect "changed input" 0 2
cmp -s "$W/out" "$W/first" && bad "a changed input gives the old output" || ok
printf 'echo more\n' >> "$W/bin"
expect "changed binary" 0 3

prog 'echo stop; exit 61'
expect "exit 61" 61 1
cp "$W/out" "$W/first"
expect "exit 61 again" 61 1
same "$W/first" "a hit of exit 61 gives other bytes"

prog 'exit 7'
expect "exit 7" 7 1
expect "exit 7 is not cached" 7 2
prog 'echo note >&2'
expect "with stderr" 0 1
expect "a run with stderr is not cached" 0 2
[ "$(cat "$W/err")" = note ] && ok || bad "stderr is lost"

prog 'cat'
: > "$W/file"
RUX_GATE_CACHE=; expect "empty cache variable" 0 1
expect "empty cache variable again" 0 2
RUX_GATE_CACHE=$W/file/x; expect "cache that cannot be written" 0 3
same "$W/in" "output differs without a cache"
RUX_GATE_CACHE=$W/cache

L=$W/lean
mkdir -p "$L/RulSem" "$L/.lake"
echo 'echo "theorems ok"; echo run >> "$N"' > "$L/check_arena.sh"
echo 'def a := 1' > "$L/RulSem/A.lean"
: > "$N"
lean() {
  cached_lean "$L" "$W/out"
  local code=$?
  [ $code = "$2" ] && [ "$(runs)" = "$3" ] && ok || bad "$1: exit $code, $(runs) runs, not exit $2, $3 runs"
}
lean "first check" 0 1
cp "$W/out" "$W/first"
rm "$W/out"
lean "unchanged sources" 0 1
same "$W/first" "a Lean hit gives other bytes"
echo x > "$L/.lake/junk.lean"
lean "a change under .lake" 0 1
echo 'def a := 2' > "$L/RulSem/A.lean"
lean "changed source" 0 2
echo 'def b := 1' > "$L/RulSem/B.lean"
lean "new source" 0 3
mv "$L/RulSem/B.lean" "$L/RulSem/C.lean"
lean "renamed source" 0 4
echo 'echo "theorems ok"; echo run >> "$N"; exit 1' > "$L/check_arena.sh"
lean "failing check" 1 5
lean "a failure is not cached" 1 6

B=$W/tools
mkdir -p "$B" "$W/g"
cat > "$B/rux" <<'SH'
#!/bin/sh
if [ "$2" = --units ]; then [ -f "$UNIT" ] && echo "lib $UNIT"; exit 0; fi
echo run >> "$N"
printf '#!/bin/sh\n'
cat
SH
for t in asm vfy x64; do printf '#!/bin/sh\ncat\n' > "$B/$t"; done
chmod +x "$B/rux" "$B/asm" "$B/vfy" "$B/x64"
export UNIT=$W/unit
echo one > "$UNIT"
echo 'echo gen' > "$W/g/rux.rux"
: > "$N"
gen() {
  rm -f "$W/g/rux_mut"
  cached_gen "$B" "$W/lib" "$W/g"
  local code=$?
  [ $code = "$2" ] && [ "$(runs)" = "$3" ] && { [ $code != 0 ] || [ -x "$W/g/rux_mut" ]; } && ok || bad "$1: exit $code, $(runs) runs, not exit $2, $3 runs"
}
gen "first build" 0 1
cp "$W/g/rux_mut" "$W/first"
gen "unchanged generator" 0 1
cmp -s "$W/g/rux_mut" "$W/first" && ok || bad "a hit gives another generator"
echo 'echo other' > "$W/g/rux.rux"
gen "changed generator source" 0 2
echo two > "$UNIT"
gen "changed library file" 0 3
echo >> "$B/x64"
gen "changed tool" 0 4
printf '#!/bin/sh\nexit 1\n' > "$B/vfy"
gen "failing build" 1 5
gen "a failed build is not cached" 1 6

echo "run cache tests: pass=$pass fail=$fail"
[ $fail -eq 0 ]
