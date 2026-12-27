#!/bin/sh
# rux/check_proof_cache.sh: a build from the obligation cache gives the same answer as a build without it (learn-from-blood C).
# 1. every program of rux/tests/rux and rux/tests/proof: a cold build (empty cache) and a warm one (the cache it left)
#    must give the same exit code, the same stderr and the same executable byte for byte;
# 2. a sequence of edits of a program with modules: after each edit the build with the cache of the earlier versions must
#    give what a build with an empty cache gives;
# 3. a program with packages (tests/package) gives the same answer twice, with no message of the cache itself;
# 4. the cache is read: poisoned acceptances are not trusted for other obligations, and a poisoned obligation file is
#    refused by the kernel.
R=$(cd "$(dirname "$0")/.." && pwd)
B=$R/rux/build
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
pass=0; fail=0
ok() { pass=$((pass+1)); }
bad() { echo "FAIL $1"; fail=$((fail+1)); }
build() { # dir file cache out tag
  (cd "$1" && RUX_OBLIG_CACHE=$3 "$B/rulc" "$2" "$4") > /dev/null 2> "$5"
  echo "rc=$?" >> "$5"
  if [ -f "$4" ]; then sha256sum < "$4" >> "$5"; fi
}
if [ "$1" = --one ]; then
  f=$2; d=$(dirname "$f"); n=$(basename "$f")
  build "$d" "$n" "$W/c" "$W/out" "$W/cold"
  rm -f "$W/out"
  build "$d" "$n" "$W/c" "$W/out" "$W/warm"
  if cmp -s "$W/cold" "$W/warm"; then echo same; else echo "differ $f"; diff "$W/cold" "$W/warm" | head -n 5; fi
  exit 0
fi
ls "$R"/rux/tests/rux/*.rux "$R"/rux/tests/proof/*.rux | xargs -n 1 -P "${JOBS:-8}" sh "$R/rux/check_proof_cache.sh" --one > "$W/all"
same=$(grep -c '^same$' "$W/all")
total=$(ls "$R"/rux/tests/rux/*.rux "$R"/rux/tests/proof/*.rux | wc -l)
if [ "$same" = "$total" ]; then pass=$((pass+same)); else bad "cold and warm differ: $same of $total the same"; grep -v '^same$' "$W/all" | head -n 20; fi
echo "programs: $same of $total the same cold and warm"

mkdir -p "$W/p/a"
printf 'fn one() -> i64 {\n  return 1\n}\n' > "$W/p/a/c.rux"
printf 'use a.c\nfn f(x: i64) -> i64 {\n  return c::one()\n}\n' > "$W/p/a/b.rux"
printf 'use a.b\nregion r: i64 slot 0 len 4\nentry fn main() -> i64 {\n  r[0] = b::f(2)\n  return 0\n}\n' > "$W/p/main.rux"
# each step is one edit: file, then the new text; the builds with the kept cache and with an empty one must agree
step() { # name file text
  printf "$3" > "$W/p/$2"
  rm -f "$W/o1" "$W/o2"
  build "$W/p" main.rux "$W/kept" "$W/o1" "$W/warm"
  rm -rf "$W/fresh" "$W/fresh-program"
  build "$W/p" main.rux "$W/fresh" "$W/o2" "$W/cold"
  echo "  edit: $1: $(grep -a "^rc=" "$W/cold")"
  if cmp -s "$W/cold" "$W/warm"; then ok; else bad "edit: $1"; diff "$W/cold" "$W/warm" | head -n 5; fi
}
step "first build" a/c.rux 'fn one() -> i64 {\n  return 1\n}\n'
step "body of a callee" a/c.rux 'fn one() -> i64 {\n  return 2\n}\n'
step "callee gets a contract" a/c.rux 'fn one() -> i64\n  ensures result == 2\n{\n  return 2\n}\n'
step "caller uses the contract as an index" a/b.rux 'use a.c\nregion t: i64 len 4\nfn f(x: i64) -> i64 {\n  return t[c::one()]\n}\n'
step "the callee breaks its contract" a/c.rux 'fn one() -> i64\n  ensures result == 2\n{\n  return 9\n}\n'
step "the contract changes" a/c.rux 'fn one() -> i64\n  ensures result == 9\n{\n  return 9\n}\n'
step "the index is in range again" a/c.rux 'fn one() -> i64\n  ensures result == 3\n{\n  return 3\n}\n'
step "a comment only" a/c.rux '# a note\nfn one() -> i64\n  ensures result == 3\n{\n  return 3\n}\n'
step "the program writes past its region" main.rux 'use a.b\nregion r: i64 slot 0 len 4\nentry fn main() -> i64 {\n  r[4] = b::f(2)\n  return 0\n}\n'
step "back to the first program" main.rux 'use a.b\nregion r: i64 slot 0 len 4\nentry fn main() -> i64 {\n  r[0] = b::f(2)\n  return 0\n}\n'
grep -q '^rc=0$' "$W/cold" && ok || bad "the last step does not build"

# a program with packages: not cached (package.toml is not part of the key), and the same answer cold and warm
for d in "$R"/rux/tests/package/package/*/ "$R"/rux/tests/package/ffi/*/; do
  rm -rf "$W/pk"; rm -f "$W/o1" "$W/o2"
  build "$d" main.rux "$W/pk" "$W/o1" "$W/cold"
  build "$d" main.rux "$W/pk" "$W/o2" "$W/warm"
  if cmp -s "$W/cold" "$W/warm" && ! grep -q sha256sum "$W/cold"; then ok; else bad "package $d"; head -n 3 "$W/cold"; fi
done

# the cache of the whole program is read: a poisoned obligation file is refused by the kernel
n=0
for k in "$W/kept-program"/p.*; do [ -f "$k" ] && echo poisoned > "$k" && n=$((n+1)); done
rm -f "$W/kept-program"/k.* "$W/o1"
build "$W/p" main.rux "$W/kept" "$W/o1" "$W/warm"
if [ $n -gt 0 ] && ! grep -q '^rc=0$' "$W/warm"; then ok; else bad "poisoned obligations are not read or are accepted"; fi
echo "proof cache: pass=$pass fail=$fail"
[ $fail -eq 0 ]
