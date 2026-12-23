#!/bin/bash
# A case with NAME.host.c is a --shared library: the host program is built with it (argv[1] = the library) and run in
# its place; it writes its value as 8 bytes.
R=$(cd "$(dirname "$0")/../../.." && pwd); B=$R/selfhost/build
D=$(cd "$(dirname "$0")" && pwd); W=$(mktemp -d -p "$D")
for f in "$D"/*.rux; do
  n=$(basename "$f" .rux); out="$W/$n"; stage=""; code=""; val=""; sh=""
  host="${f%.rux}.host.c"; if [ -f "$host" ]; then sh=--shared; fi
  if ! "$B/rux" < "$f" > "$out.rul" 2> "$out.e1"; then stage="compiler"
  elif ! "$B/asm" < "$out.rul" > "$out.rl" 2> "$out.e2"; then stage="asm"
  elif ! "$B/vfy" $sh < "$out.rl" > "$out.vrl" 2> "$out.e3"; then stage="vfy"
  elif ! "$B/x64" $sh < "$out.vrl" > "$out.exe" 2> "$out.e4"; then stage="x64"
  elif [ -n "$sh" ] && ! cc -O0 -o "$out.host" "$host" -ldl 2> "$out.e5"; then stage="host (cc)"
  fi
  if [ -n "$stage" ]; then res="REFUSED at $stage"
  else chmod +x "$out.exe"; run=("$out.exe"); if [ -n "$sh" ]; then run=("$out.host" "$out.exe"); fi
    timeout 5 "${run[@]}" > "$out.out" 2>/dev/null; code=$?
    val=$(od -An -td8 -N8 "$out.out" | tr -d ' ')
    if ([ "$code" -ge 70 ] && [ "$code" -le 76 ] || [ "$code" -eq 63 ]); then res="TRAP exit=$code"; else res="RAN value=$val exit=$code"; fi
  fi
  case "$n" in
    refuse_*|trap_*) if [[ "$res" == REFUSED* || "$res" == TRAP* ]]; then verdict=PASS; else verdict="FAIL (bypass: ran without trap)"; fi ;;
    ok_*) exp=$(cat "${f%.rux}.expect" 2>/dev/null); if [[ "$res" == "RAN value=$exp "* ]]; then verdict=PASS; else verdict="FAIL (expected value $exp)"; fi ;;
  esac
  echo "$n | $res | $verdict"
done
rm -rf "$W"
