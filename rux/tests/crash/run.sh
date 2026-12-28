#!/bin/bash
# The crash-proof corpus (doc/design/crash-proof-plan.md, P0). Each NAME.rux goes through `rulc` (default mode: obligations and the
# proof kernel), as a user builds a program, and NAME.expect says what must happen:
#   line 1: `refused TEXT`: rulc refuses the program and its stderr holds TEXT; or `value V`: rulc builds it and the program
#           (run with no arguments, so sys_argc() is 0) returns V from main (its 8 bytes on stdout, exit code 0).
#   line 2 (optional): `dev exit N` or `dev value V`: the same, built with --dev (run-time checks, no obligations, no
#           kernel). This keeps the crash that the refusal prevents in view (exit N: a trap code 70..78).
# The tests/attack corpus runs the pipeline without the proof (rux, asm, vfy, x64); this one is the user's view.
# Usage: run.sh [NAME.rux ...]; prints one line per case and a summary; exit 1 when a case fails.
R=$(cd "$(dirname "$0")/../../.." && pwd); B=$R/rux/build
D=$(cd "$(dirname "$0")" && pwd)
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
# res EXE: `exit N` when the program exits with N != 0, else `value V` (the 8 bytes main returns)
res() {
  timeout 5 "$1" > "$1.o" 2> "$1.e"; c=$?
  if [ "$c" != 0 ]; then echo "exit $c"; else echo "value $(od -An -td8 -N8 "$1.o" | tr -d ' ')"; fi
}
one() {
  f=$(cd "$(dirname "$1")" && pwd)/$(basename "$1"); n=$(basename "$f" .rux); e="${f%.rux}.expect"; o="$W/$n"
  want=$(sed -n 1p "$e"); un=$(sed -n 2p "$e"); ue=$(sed -n 3p "$e"); v=PASS; got=
  if (cd "$(dirname "$f")" && "$B/rulc" "$f" "$o.exe") > "$o.out" 2> "$o.err"; then
    got=$(res "$o.exe")
    [ "$want" = "$got" ] || v="FAIL (want $want)"
  else
    got=refused
    case $want in
      "refused "*) grep -qF -- "${want#refused }" "$o.err" || v="FAIL (stderr lacks: ${want#refused })" ;;
      *) v="FAIL (want $want): $(grep -m1 . "$o.err")" ;;
    esac
  fi
  if [ -n "$un" ]; then
    if (cd "$(dirname "$f")" && "$B/rulc" --dev "$f" "$o.u") > /dev/null 2>&1; then
      ug="dev $(res "$o.u")"
    else ug="dev: not built"; fi
    [ "$un" = "$ug" ] || v="FAIL (want $un, got $ug)"
    if [ -n "$ue" ]; then grep -qF -- "${ue#dev stderr }" "$o.u.e" 2> /dev/null || v="FAIL (dev stderr lacks: ${ue#dev stderr })"; fi
  fi
  echo "$n | $got | $v"
}
if [ $# = 0 ]; then set -- "$D"/*.rux; fi
fail=0; pass=0
for f in "$@"; do
  l=$(one "$f"); echo "$l"
  case $l in *"| PASS") pass=$((pass + 1)) ;; *) fail=$((fail + 1)) ;; esac
done
echo "crash: $pass pass, $fail fail"
[ "$fail" = 0 ]
