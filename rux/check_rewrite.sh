#!/bin/sh
# rux/check_rewrite.sh: `rul rewrite` adds the `mut` marks that the compiler warns about (learn-from-blood M).
R=$(cd "$(dirname "$0")/.." && pwd)
B=$R/rux/build
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
pass=0; fail=0
ok() { pass=$((pass+1)); }
bad() { echo "FAIL $1"; fail=$((fail+1)); }
mkdir -p "$W/a" "$W/want/a"
# a program and a module with calls that write a region parameter, one of them marked already, one that only reads
cat > "$W/a/m.rux" <<'EOM'
fn set(r: region i64) -> i64 {
  r[0] = 1
  return 0
}
fn twice(r: region i64) -> i64 {
  # a comment with set(r) stays as it is
  return set(r)
}
EOM
cat > "$W/main.rux" <<'EOM'
cap STDIO

use a.m

region v: i64 slot 0 len 4
region w: i64 slot 1 len 4

fn get(r: region i64) -> i64 {
  return r[0]
}

fn copy(from: region i64, to: region i64) -> i64 {
  to[0] = from[0]
  return 0
}

entry fn main() -> i64 {
  let a = m::twice(v)
  let b = copy(v, w) + copy(v, mut w)
  let c = get(w)
  sys_exit(c + a + b)
  return 0
}
EOM
sed 's/return set(r)$/return set(mut r)/' "$W/a/m.rux" > "$W/want/a/m.rux"
sed 's/m::twice(v)/m::twice(mut v)/; s/copy(v, w)/copy(v, mut w)/' "$W/main.rux" > "$W/want/main.rux"
build() { (cd "$W" && "$B/rulc" main.rux "$W/exe") > /dev/null 2> "$W/err" && { timeout 10 "$W/exe"; echo $?; }; }
before=$(build)
grep -q 'warning' "$W/err" && ok || bad "no warning before the rewrite"
cp "$W/main.rux" "$W/main.was"
(cd "$W" && "$B/rul" rewrite --check main.rux a/m.rux) > "$W/out" 2>&1; code=$?
[ $code = 1 ] && cmp -s "$W/main.rux" "$W/main.was" && ok || bad "--check: exit $code, or a file was changed"
(cd "$W" && "$B/rul" rewrite main.rux a/m.rux) > "$W/out" 2>&1 || bad "rewrite fails: $(cat "$W/out")"
cmp -s "$W/main.rux" "$W/want/main.rux" && ok || { bad "program"; diff "$W/main.rux" "$W/want/main.rux"; }
cmp -s "$W/a/m.rux" "$W/want/a/m.rux" && ok || { bad "module"; diff "$W/a/m.rux" "$W/want/a/m.rux"; }
after=$(build)
[ ! -s "$W/err" ] && ok || bad "a warning is left: $(head -n 2 "$W/err")"
[ -n "$after" ] && [ "$before" = "$after" ] && ok || bad "the program behaves otherwise: $before / $after"
(cd "$W" && "$B/rul" rewrite --check main.rux a/m.rux) > "$W/out" 2>&1 && ok || bad "a second run still finds something: $(cat "$W/out")"
printf 'fn broken( {\n' > "$W/b.rux"; cp "$W/b.rux" "$W/b.was"
if (cd "$W" && "$B/rul" rewrite b.rux) > "$W/out" 2>&1; then bad "a file with a syntax error is accepted"; else cmp -s "$W/b.rux" "$W/b.was" && ok || bad "a refused file is changed"; fi
echo "rewrite: pass=$pass fail=$fail"
[ $fail -eq 0 ]
