#!/bin/sh
R=$(cd "$(dirname "$0")/.." && pwd)
T=$R/selfhost/tests/proof/format
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
K=${KERNEL:-$W/oblig}
pass=0; fail=0
bad() { echo "FAIL $1: $2"; fail=$((fail+1)); }
if [ -z "$KERNEL" ] && ! "$R/selfhost/build/rulc" --allow-unverified "--lib=$R/selfhost" "$R/selfhost/proof/oblig.rux" "$K" > /dev/null 2> "$W/kerr"; then
  echo "FAIL kernel: $(head -n 1 "$W/kerr")"
  exit 1
fi
for f in "$T"/*.oblig "$T"/*.awk; do
  n=${f##*/}; n=${n%.*}
  case $f in
    *.awk) f=$W/in; LC_ALL=C awk -f "$T/$n.awk" > "$f" ;;
  esac
  "$K" < "$f" > "$W/out" 2> "$W/err"
  code=$?
  if [ -f "$T/$n.out" ]; then
    want=0; : > "$W/none"; o=$T/$n.out; e=$W/none
  else
    want=1; : > "$W/none"; o=$W/none; e=$T/$n.err
  fi
  if [ $code != $want ]; then bad "$n" "exit $code, want $want: $(head -c 200 "$W/out" "$W/err" | tr '\n' ' ')"; continue; fi
  cmp -s "$W/out" "$o" || { bad "$n" "stdout differs: $(head -n 1 "$W/out")"; continue; }
  cmp -s "$W/err" "$e" || { bad "$n" "stderr differs: $(head -n 1 "$W/err")"; continue; }
  pass=$((pass+1))
done
echo "oblig format: pass=$pass fail=$fail"
[ $fail -eq 0 ]
