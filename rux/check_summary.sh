#!/bin/sh
# rux/check_summary.sh: `vfy --summary` (the data of `rul check`) against the Rust oracle lines
# in rux/golden/check/summary.txt (written by golden/check/regen.py). Per line: assemble the
# source, run vfy --summary with the mode flag, compare the line. A source the Rul tools do not
# support yet (asm or vfy exit 2) counts as unsupported. A line `refused <error>` expects vfy to reject
# the source (exit 1) with that first error line; any other result counts as different. Needs rux/build (rux/bootstrap.sh), no Rust. Exit 1 when any differs.
R=$(cd "$(dirname "$0")/.." && pwd)
B=$R/rux/build
T=$(mktemp -d "${TMPDIR:-/tmp}/checksum.XXXXXX")
trap 'rm -rf "$T"' EXIT
same=0; refused=0; ndiff=0; unsup=0
while read -r mode path want; do
  flag=; [ "$mode" = exe ] || flag=--$mode
  in=$R/$path
  case $path in
    *.rux)  # a Rux source is lowered to Rul text first (the lowering of a source that does not compile is a difference)
      # run in the directory of the source: a module of the program (`use DIR.FILE`) is found there first (D-N2)
      if ! (cd "$(dirname "$R/$path")" && "$B/rux" "$(basename "$path")" "--lib=$R/stdlib" "--lib=$R" < "$R/$path" > "$T/src.rul" 2> "$T/err"); then
        ndiff=$((ndiff+1)); echo "DIFF $mode $path (rux does not lower it)"; continue
      fi
      in=$T/src.rul ;;
  esac
  if ! "$B/asm" < "$in" > "$T/p.rl" 2> "$T/err"; then
    unsup=$((unsup+1)); continue
  fi
  code=0
  "$B/vfy" --summary $flag < "$T/p.rl" > "$T/out" 2> "$T/err" || code=$?
  if [ "$code" = 2 ]; then unsup=$((unsup+1)); continue; fi
  got=$(cat "$T/out")
  [ "$code" != 1 ] || got="refused $(head -n 1 "$T/err")"
  if [ "$code" = 0 ] && [ "$got" = "$want" ]; then
    same=$((same+1))
  elif [ "$code" = 1 ] && [ "$got" = "$want" ]; then
    refused=$((refused+1))
  else
    ndiff=$((ndiff+1)); echo "DIFF $mode $path (exit $code)"
    echo "  want $want"; echo "  got  $got"
  fi
done < "$R/rux/golden/check/summary.txt"
echo "summary: $same same, $refused refused as expected, $ndiff different, $unsup unsupported"
[ "$ndiff" -eq 0 ]
