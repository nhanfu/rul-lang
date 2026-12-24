#!/bin/sh
# selfhost/check_win_argc.sh: the argv of the PE backend (M6). argc_exit exits with SysArgc + 40,
# and SysArgc excludes argv[0], so the exit code is 40 + the number of arguments.
# 1. Structure (runs on any host with objdump): the PE image of argc_exit, built by the bootstrapped
#    backend with TARGET_WIN = 1, passes check_win_argc.py structure.
# 2. Behaviour: exit code 40 with no arguments (golden/aarch64/cases.txt), 42 with two arguments and
#    43 with three (the oracle: rul run -- a b, rul run -- a b c). Runs on a Windows host
#    (MINGW*/MSYS*/CYGWIN*) or under wine; anywhere else it is reported as PENDING-CI.
# Usage: selfhost/check_win_argc.sh
set -u
R=$(cd "$(dirname "$0")/.." && pwd)
S=$R/selfhost
ASM=${ASM:-$S/build/asm}; VFY=${VFY:-$S/build/vfy}; X64=${X64:-$S/build/x64}
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1
sed 's/^const TARGET_WIN = 0$/const TARGET_WIN = 1/' "$S/x64.rux" | "$S/build/rux" x64.rux "--lib=$R/stdlib" > w.rul
"$ASM" < w.rul > w.rl && "$VFY" < w.rl > w.vrl && "$X64" < w.vrl > wpe && chmod +x wpe \
  || { echo "backend build failed"; exit 1; }
"$ASM" < "$S/tests/m4-a64/argc_exit.rul" > a.rl && "$VFY" < a.rl > a.vrl \
  && ./wpe < a.vrl > argc.exe && chmod +x argc.exe \
  || { echo "argc_exit: compile failed"; exit 1; }
bad=0
python3 -I "$S/check_win_argc.py" structure "$T/argc.exe" || bad=1

want=$(awk '$1 == "selfhost/tests/m4-a64/argc_exit.rul" { print $2 }' "$S/golden/aarch64/cases.txt")
host=$(uname -s)
runnable=0; WINE=
case "$host" in
  MINGW*|MSYS*|CYGWIN*) runnable=1 ;;
  *) if command -v wine >/dev/null 2>&1; then WINE=wine; runnable=1; fi ;;
esac

expect() { # want args...: the image run with args must exit with want
  w=$1; shift
  if [ -n "$WINE" ]; then
    timeout 60 "$WINE" "$T/argc.exe" "$@" < /dev/null > /dev/null 2> /dev/null; got=$?
  else
    timeout 20 "$T/argc.exe" "$@" < /dev/null > /dev/null 2> /dev/null; got=$?
  fi
  if [ "$got" = "$w" ]; then
    echo "argc: $# argument(s) -> exit $got, want $w: ok"
  else
    echo "FAIL argc: $# argument(s) -> exit $got, want $w"; bad=1
  fi
}
if [ "$runnable" = 1 ]; then
  expect "$want"
  expect 42 a b
  expect 43 a b c
else
  echo "argc: behaviour PENDING-CI (host $host runs no PE image; want exit $want, 42 and 43)"
fi
[ $bad -eq 0 ]
