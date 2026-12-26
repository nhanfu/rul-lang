#!/bin/sh
R=$(cd "$(dirname "$0")/.." && pwd)
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
export PYTHONDONTWRITEBYTECODE=1
pass=0; fail=0
bad() { echo "FAIL $name: $1"; ok=0; }
finish() { if [ $ok = 1 ]; then echo "PASS $name"; pass=$((pass+1)); else fail=$((fail+1)); fi; }
build() { "$R/selfhost/build/rulc" "$1" "$W/exe" > "$W/build" 2>&1 && [ ! -s "$W/build" ] || bad "$2: $(head -n 1 "$W/build")"; }
run() {
  timeout 10 "$W/exe" < /dev/null > "$W/out" 2> "$W/err"; code=$?
  got=$(od -An -v -t d8 "$W/out" | tr -d ' \n')
  [ "$code" = "$1" ] || bad "exit code $code, not $1"
  [ "$got" = "$2" ] || bad "output '$got', not '$2'"
  [ ! -s "$W/err" ] || bad "$(head -n 1 "$W/err")"
}
certificate() {
  "$R/selfhost/build/rux" "$name.rux" --oblig < "$1" > "$W/oblig" 2> "$W/err" || { bad "no certificate: $(head -n 1 "$W/err")"; return; }
  "$R/selfhost/build/oblig" < "$W/oblig" > "$W/log" 2>&1 || bad "the proof kernel refuses the certificate: $(head -n 1 "$W/log")"
  python3 "$R/selfhost/crosskernel/check.py" < "$W/oblig" > "$W/log" 2>&1 || bad "the second checker refuses the certificate: $(head -n 1 "$W/log")"
}
while read -r name want; do
  file=$R/examples/sort/$name.rux
  ok=1
  if [ ! -f "$file" ]; then bad "missing $file"; finish; continue; fi
  build "$file" "does not build"
  if [ $ok = 1 ]; then run 0 "$want"; certificate "$file"; fi
  if grep -q '^  cost ' "$file"; then
    python3 "$R/selfhost/cost/interpret.py" "$file" > "$W/log" 2>&1 || bad "the counting interpreter: $(head -n 1 "$W/log")"
    grep -q ": $name: runs=" "$W/log" || bad "the counting interpreter: $(head -n 1 "$W/log")"
  fi
  finish

  ok=1
  sed "s/^  let sorted = $name(8)\$/  let sorted = 0/" "$file" > "$W/unsorted.rux"
  name=${name}_not_called
  if cmp -s "$file" "$W/unsorted.rux"; then bad "the call was not found"; else
    build "$W/unsorted.rux" "does not build"
    if [ $ok = 1 ]; then run 1 ""; fi
  fi
  finish
done << 'EOF'
insertion 12345789
selection 12345789
bubble 12345789
counting 2357799
EOF
echo "sort tests: pass=$pass fail=$fail"
[ $fail -eq 0 ]
