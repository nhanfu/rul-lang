#!/bin/bash
# The crash-proof corpus (doc/design/crash-proof-plan.md, P0). Each NAME.rux goes through `rulc` (default mode: obligations and the
# proof kernel), as a user builds a program, and NAME.expect says what must happen:
#   line 1: `refused TEXT`: rulc refuses the program and its stderr holds TEXT; or `value V`: rulc builds it and the program
#           (run with no arguments, so sys_argc() is 0) returns V from main (its 8 bytes on stdout, exit code 0); or
#           `exit N`: rulc builds it as proved and it ends with N: a code that no obligation covers (the o* cases). When such
#           a case fails because rulc now refuses the program, move it to c* and correct the table.
#   line 2 (optional): `dev exit N` or `dev value V`: the same, built with --dev (run-time checks, no obligations, no
#           kernel). x86-64 code has no run-time checks by default, so only the cases that are still stopped
#           have this line (division, requires/ensures, syscall ranges, region allocation).
# The tests/attack corpus runs the pipeline without the proof (rux, asm, vfy, x64); this one is the user's view.
# NAME.in, when it exists, is the argument of the program (the data file of a pipeline).
# Without a NAME it also checks the table of doc/design/crash-proof-plan.md (section 5, P4): each trap code of
# x6/base.rux has a row, each case that the table names exists, and each o* case is named in the table.
# Usage: run.sh [NAME.rux ...]; prints one line per case and a summary; exit 1 when a case fails.
R=$(cd "$(dirname "$0")/../../.." && pwd); B=$R/rux/build
D=$(cd "$(dirname "$0")" && pwd)
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
# res EXE [IN]: `exit N` when the program exits with N != 0, else `value V` (the 8 bytes main returns)
res() {
  timeout 5 "$1" ${2:+"$2"} > "$1.o" 2> "$1.e"; c=$?
  if [ "$c" != 0 ]; then echo "exit $c"; else echo "value $(od -An -td8 -N8 "$1.o" | tr -d ' ')"; fi
}
one() {
  f=$(cd "$(dirname "$1")" && pwd)/$(basename "$1"); n=$(basename "$f" .rux); e="${f%.rux}.expect"; o="$W/$n"
  want=$(sed -n 1p "$e"); un=$(sed -n 2p "$e"); ue=$(sed -n 3p "$e"); v=PASS; got=
  i="${f%.rux}.in"; [ -f "$i" ] || i=
  if (cd "$(dirname "$f")" && "$B/rulc" "$f" "$o.exe") > "$o.out" 2> "$o.err"; then
    got=$(res "$o.exe" "$i")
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
      ug="dev $(res "$o.u" "$i")"
    else ug="dev: not built"; fi
    [ "$un" = "$ug" ] || v="FAIL (want $un, got $ug)"
    if [ -n "$ue" ]; then grep -qF -- "${ue#dev stderr }" "$o.u.e" 2> /dev/null || v="FAIL (dev stderr lacks: ${ue#dev stderr })"; fi
  fi
  echo "$n | $got | $v"
}
fail=0; pass=0
# table: the codes and the cases of the table of trap codes against the source and the corpus
table() {
  t="$W/table"; sed -n '/^<!-- trap-codes -->$/,/^<!-- end trap-codes -->$/p' "$R/doc/design/crash-proof-plan.md" > "$t"
  [ -s "$t" ] || echo "the table is missing"
  for c in $(sed -n 's/^K_TRAP\([0-9]*\) = .*/\1/p' "$R/rux/x6/base.rux") 63 78; do
    grep -q "^| $c |" "$t" || echo "no row for code $c"
  done
  for n in $(grep -oE '`[cso][0-9][0-9]_[a-z0-9_]+`' "$t" | tr -d '`' | sort -u); do
    [ -f "$D/$n.rux" ] || echo "the table names $n, which does not exist"
  done
  for n in "$D"/o*.rux; do
    n=$(basename "$n" .rux); grep -q "\`$n\`" "$t" || echo "the table does not name $n"
  done
}
if [ $# = 0 ]; then
  set -- "$D"/*.rux
  m=$(table)
  if [ -z "$m" ]; then echo "table of trap codes | ok | PASS"; pass=1; else echo "table of trap codes | $m | FAIL"; fail=1; fi
fi
for f in "$@"; do
  l=$(one "$f"); echo "$l"
  case $l in *"| PASS") pass=$((pass + 1)) ;; *) fail=$((fail + 1)) ;; esac
done
echo "crash: $pass pass, $fail fail"
[ "$fail" = 0 ]
