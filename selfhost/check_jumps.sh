#!/bin/sh
R=$(cd "$(dirname "$0")/.." && pwd)
RULC=${RULC:-$R/selfhost/build/rulc}
T=$R/selfhost/tests/jumps
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
pass=0; fail=0
bad() { echo "FAIL $1: $2"; fail=$((fail+1)); }
[ $# -gt 0 ] || set -- $(cd "$T" && ls *.rux | sed 's/\.rux$//')
for n in "$@"; do
  read -r kind want < "$T/$n.expect"
  rm -f "$W/exe"
  (cd "$T" && "$RULC" "$n.rux" "$W/exe") > /dev/null 2> "$W/err"; code=$?
  first=$(head -n 1 "$W/err")
  case $kind in
    value|trap)
      [ "$code" = 0 ] && [ -x "$W/exe" ] && ! grep -q 'NOT VERIFIED' "$W/err" || { bad "$n" "not proved: $first"; continue; }
      timeout 10 "$W/exe" > "$W/out" 2> /dev/null; code=$?
      if [ "$kind" = value ]; then got=$(od -An -td8 -N8 "$W/out" | tr -d ' '); else got=$code; fi
      [ "$got" = "$want" ] || { bad "$n" "$kind $got, not $want"; continue; } ;;
    refused)
      [ "$code" != 0 ] && [ ! -e "$W/exe" ] || { bad "$n" "accepted"; continue; }
      grep -qF "rulc: NOT VERIFIED: $n.rux: $want" "$W/err" || { bad "$n" "another text: $first"; continue; }
      (cd "$T" && "$RULC" --allow-unverified "$n.rux" "$W/exe") > /dev/null 2>&1 && [ -x "$W/exe" ] || { bad "$n" "--allow-unverified does not build it"; continue; } ;;
    error)
      [ "$code" != 0 ] && [ ! -e "$W/exe" ] && grep -qF "$want" "$W/err" || { bad "$n" "another text: $first"; continue; } ;;
    *) bad "$n" "unknown expectation $kind"; continue ;;
  esac
  pass=$((pass+1))
done
echo "jump tests: pass=$pass fail=$fail"
[ $fail -eq 0 ]
