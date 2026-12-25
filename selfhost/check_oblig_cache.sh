#!/bin/sh
R=$(cd "$(dirname "$0")/.." && pwd)
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
pass=0; fail=0
ok() { pass=$((pass+1)); }
bad() { echo "FAIL $1"; fail=$((fail+1)); }
mkdir -p "$W/b/selfhost" "$W/p/a"
cp -r "$R/selfhost/build" "$W/b/selfhost/build"
ln -s "$R/stdlib" "$W/b/stdlib"
ln -s "$R/selfhost/rux" "$W/b/selfhost/rux"
B=$W/b/selfhost/build
C=$W/cache
printf 'fn one() -> i64 {\n  return 1\n}\n' > "$W/p/a/c.rux"
printf 'use a.c\nfn f(x: i64) -> i64 {\n  return c::one()\n}\n' > "$W/p/a/b.rux"
printf 'use a.b\nentry fn main() -> i64 {\n  return b::f(2)\n}\n' > "$W/p/main.rux"
build() { (cd "$W/p" && RUX_OBLIG_CACHE=$C "$B/rulc" main.rux "$W/out") > "$W/log" 2> "$W/err"; }
entries() { ls "$C" | wc -l; }
poison() { for k in "$C"/*; do echo poisoned > "$k"; done; }
expect() {
  if build; then code=0; else code=1; fi
  [ "$code" = 0 ] || { bad "$1: rulc fails: $(head -n 1 "$W/err")"; return; }
  [ "$(entries)" = "$2" ] || { bad "$1: $(entries) entries, not $2"; return; }
  ok
}

expect "first build" 2
found=0
for m in c b; do
  (cd "$W/p" && "$B/rux" a/$m.rux --module --oblig "--lib=$R/stdlib" "--lib=$R/selfhost/rux" "--lib=$R" --lib=. < a/$m.rux) > "$W/fresh"
  for k in "$C"/*; do if cmp -s "$k" "$W/fresh"; then found=$((found+1)); break; fi; done
done
[ $found = 2 ] && ok || bad "an entry does not equal a serial run ($found of 2)"
first=$(cd "$W/p" && "$B/rux" main.rux --units < main.rux | head -n 1 | cut -d' ' -f1)
cp "$W/out" "$W/out.miss"
expect "unchanged build" 2
cmp -s "$W/out" "$W/out.miss" && ok || bad "a hit gives another program"

cp -r "$C" "$W/good"
poison
if build; then bad "unchanged sources do not read the cache"
else [ "$(head -n 1 "$W/err")" = "rulc: the module $first is refused by the proof kernel" ] && ok || bad "unexpected error: $(head -n 1 "$W/err")"; fi
rm -rf "$C"; cp -r "$W/good" "$C"

printf 'fn f(x: i64) -> i64 {\n  return 7\n}\n' > "$W/p/a/b.rux"
expect "changed module" 3

printf 'fn one() -> i64 {\n  return 2\n}\n' > "$W/p/a/c.rux"
printf 'use a.c\nfn f(x: i64) -> i64 {\n  return c::one()\n}\n' > "$W/p/a/b.rux"
rm -rf "$C"; cp -r "$W/good" "$C"; poison
expect "changed library file" 4

rm -rf "$C"; cp -r "$W/good" "$C"; poison
printf 'fn one() -> i64 {\n  return 1\n}\n' > "$W/p/a/c.rux"
printf '\0' >> "$B/rux"
expect "changed rux binary" 4

rm -rf "$C"
(cd "$W/p" && RUX_OBLIG_CACHE= HOME="$W/home" "$B/rulc" main.rux "$W/out") > /dev/null 2> "$W/err" && [ ! -e "$W/home" ] && [ ! -e "$C" ] && ok || bad "an empty RUX_OBLIG_CACHE still caches"
(cd "$W/p" && env -u RUX_OBLIG_CACHE HOME="$W/home" "$B/rulc" main.rux "$W/out") > /dev/null 2> "$W/err" && [ -d "$W/home/.cache/rux-oblig" ] && ok || bad "no cache under HOME by default"
: > "$W/file"
(cd "$W/p" && RUX_OBLIG_CACHE=$W/file/x "$B/rulc" main.rux "$W/out") > /dev/null 2> "$W/err" && ok || bad "a cache that cannot be written stops the build: $(head -n 1 "$W/err")"

mkdir -p "$W/q/a"
printf 'fn one() -> i64 {\n  return 1\n}\n' > "$W/q/a/z.rux"
: > "$W/q/main.rux"
body='  return 0'
for i in 1 2 3 4 5 6 7 8; do
  printf 'use a.z\nfn f%s() -> i64 {\n  return z::one() + %s\n}\n' $i $i > "$W/q/a/m$i.rux"
  printf 'use a.m%s\n' $i >> "$W/q/main.rux"
  body="$body + m$i::f$i()"
done
printf 'entry fn main() -> i64 {\n%s\n}\n' "$body" >> "$W/q/main.rux"
rm -rf "$C"
(cd "$W/q" && RUX_OBLIG_CACHE=$C "$B/rulc" main.rux "$W/out") > "$W/log" 2> "$W/err" && [ "$(entries)" = 9 ] && ok || bad "modules checked side by side: $(entries) entries, not 9: $(head -n 1 "$W/err")"

echo "obligation cache tests: pass=$pass fail=$fail"
[ $fail -eq 0 ]
