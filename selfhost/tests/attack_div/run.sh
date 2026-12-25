#!/bin/bash
R=$(cd "$(dirname "$0")/../../.." && pwd); B=$R/selfhost/build
D=$(cd "$(dirname "$0")" && pwd)
if [ $# = 0 ]; then
  W=$(mktemp -d -p "$D")
  printf '%s\0' "$D"/*.rux | xargs -0 -P "${JOBS:-8}" -I{} bash -c 'bash "$0" "$1" "$2" > "$2/$(basename "$1" .rux).line"' "$D/run.sh" {} "$W"
  for f in "$D"/*.rux; do
    n=$(basename "$f" .rux)
    if [ -s "$W/$n.line" ]; then cat "$W/$n.line"; else echo "$n | no result | FAIL"; fi
  done
  rm -rf "$W"
  exit 0
fi
W=$2
for f in "$1"; do
  n=$(basename "$f" .rux); out="$W/$n"; stage=""; code=""; val=""
  if ! "$B/rux" < "$f" > "$out.rul" 2> "$out.e1"; then stage="compiler"
  elif ! "$B/asm" < "$out.rul" > "$out.rl" 2> "$out.e2"; then stage="asm"
  elif ! "$B/vfy" < "$out.rl" > "$out.vrl" 2> "$out.e3"; then stage="vfy"
  elif ! "$B/x64" < "$out.vrl" > "$out.exe" 2> "$out.e4"; then stage="x64"
  fi
  if [ -n "$stage" ]; then res="REFUSED at $stage"
  else chmod +x "$out.exe"; timeout 5 "$out.exe" > "$out.out" 2>/dev/null; code=$?
    val=$(od -An -td8 -N8 "$out.out" | tr -d ' ')
    if ([ "$code" -ge 70 ] && [ "$code" -le 76 ] || [ "$code" -eq 63 ] || [ "$code" -eq 78 ]); then res="TRAP exit=$code"; else res="RAN value=$val exit=$code"; fi
  fi
  case "$n" in
    refuse_*|trap_*) if [[ "$res" == REFUSED* || "$res" == TRAP* ]]; then verdict=PASS; else verdict="FAIL (bypass: ran without trap)"; fi ;;
    ok_*) exp=$(cat "${f%.rux}.expect" 2>/dev/null); if [[ "$res" == "RAN value=$exp "* ]]; then verdict=PASS; else verdict="FAIL (expected value $exp)"; fi ;;
  esac
  echo "$n | $res | $verdict"
done
