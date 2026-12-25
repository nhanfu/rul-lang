#!/bin/sh
R=$(cd "$(dirname "$0")/.." && pwd)
B=$R/selfhost/build
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
pass=0; fail=0
ok() { pass=$((pass+1)); }
bad() { echo "FAIL $1"; fail=$((fail+1)); }
image() { "$B/rux" "$1" < "$W/$1.rux" > "$W/$1.rul" 2> /dev/null && "$B/asm" < "$W/$1.rul" > "$W/$1.rl" || bad "$1 does not assemble"; }
refuses() {
  t=$1; n=$2; shift 2
  "$@" < "$W/$n.rl" > "$W/o" 2> "$W/e"; code=$?
  [ "$code" != 0 ] && [ "$code" -lt 126 ] && [ ! -s "$W/o" ] && [ -s "$W/e" ] && ok || bad "$t does not refuse $n: exit $code, $(wc -c < "$W/o") bytes"
}
named() { grep -q "^ERR @depth(N) is not supported by the $3 backend" "$W/e" && ok || bad "$1 does not name @depth for $2: $(head -n 1 "$W/e")"; }
runs() {
  "$B/tier0" < "$W/$1.rl" > "$W/o" 2> "$W/e"; code=$?
  [ "$code" = "$2" ] && grep -q "$3" "$W/$4" && ok || bad "tier0 $1: exit $code, $(head -n 1 "$W/$4")"
}
traps() {
  chmod +x "$W/exe"; "$W/exe" > /dev/null 2>&1; code=$?
  [ "$code" = "$2" ] && ok || bad "$1: exit $code, not $2"
}
cp "$R/selfhost/tests/rux/depth_over.rux" "$W/over.rux"
printf 'fn f(x: i64) -> i64 @depth(3) {\n  return x + 1\n}\nentry fn main() -> i64 {\n  return f(1)\n}\n' > "$W/flat.rux"
image over; image flat
"$B/rulc" --no-kernel "$R/selfhost/wasm/wasm.rux" "$W/wasm" 2> "$W/e" || bad "wasm does not build: $(head -n 1 "$W/e")"
: > "$W/data"
for n in over flat; do
  refuses a64 $n "$B/a64"; named a64 $n aarch64
  refuses a64m $n "$B/a64m"; named a64m $n aarch64
  refuses wasm $n "$W/wasm"; named wasm $n wasm
  refuses tier2 $n "$B/tier2" "$W/data"
  "$B/rul" link "$W/$n.rul" -o "$W/linked.rl" --entry main < /dev/null > "$W/e" 2>&1; code=$?
  [ "$code" != 0 ] && grep -q '@depth' "$W/e" && [ ! -e "$W/linked.rl" ] && ok || bad "rul link does not refuse $n: exit $code"
done
cp "$R/selfhost/tests/rux/depth_rec.rux" "$W/rec.rux"; image rec
[ "$("$B/tier0" < "$W/rec.rl" > "$W/o" 2> "$W/e"; echo $?)" = 0 ] && ok || bad "tier0 rec: $(head -n 1 "$W/e")"
cat > "$W/inner.rux" <<'EOF'
cap DIVERGE
fn free(n: i64) -> i64 {
  if n < 1 {
    return 0
  }
  return free(n - 1)
}
fn tight(n: i64) -> i64 @depth(4) {
  return free(n)
}
fn wide(n: i64) -> i64 @depth(100) {
  return tight(n)
}
entry fn main() -> i64 {
  return free(50) + wide(LEVEL) + free(50)
}
EOF
sed 's/LEVEL/2/' "$W/inner.rux" > "$W/fits.rux"; sed 's/LEVEL/3/' "$W/inner.rux" > "$W/deep.rux"
image fits; image deep
runs flat 0 . o
runs fits 0 . o
runs over 1 '@depth(N)' e
runs deep 1 '@depth(N)' e
for n in fits:0 rec:0 deep:70; do
  if "$B/vfy" < "$W/${n%:*}.rl" > "$W/v" 2> "$W/e" && "$B/x64" < "$W/v" > "$W/exe" 2> "$W/e"; then traps "x64 ${n%:*}" "${n#*:}"; else bad "x64 $n: $(head -n 1 "$W/e")"; fi
done
if "$B/vfy" < "$W/over.rl" > "$W/v" 2> "$W/e" && "$B/x64" < "$W/v" > "$W/exe" 2> "$W/e"; then traps x64 70; else bad "x64: $(head -n 1 "$W/e")"; fi
if "$B/opt" < "$W/over.rl" > "$W/opt.rl" 2> "$W/e" && "$B/vfy" < "$W/opt.rl" > "$W/v" 2> "$W/e" && "$B/x64" < "$W/v" > "$W/exe" 2> "$W/e"; then traps "opt then x64" 70; else bad "opt: $(head -n 1 "$W/e")"; fi
if "$B/decompile" < "$W/over.rl" > "$W/dc.rul" 2> "$W/e" && "$B/asm" < "$W/dc.rul" > "$W/dc.rl" 2> "$W/e" && "$B/vfy" < "$W/dc.rl" > "$W/v" 2> "$W/e" && "$B/x64" < "$W/v" > "$W/exe" 2> "$W/e"; then traps "decompile then asm" 70; else bad "decompile then asm loses the bound: $(head -n 1 "$W/e") $(head -n 1 "$W/dc.rl")"; fi
echo "depth backends: pass=$pass fail=$fail"
[ $fail -eq 0 ]
