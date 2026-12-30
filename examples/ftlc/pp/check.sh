#!/bin/sh
# check.sh FTLC PP [FILE...]: compare `PP FILE` with `FTLC -E FILE` byte for byte. FTLC is the C++ compiler, PP the built
# pp.rux. Without files, every .c and .cpp of tests/ is compared. INC is the include directory (default inc). As FTLC does,
# a .c or .h file is read as C and everything else as C++.
D=$(cd "$(dirname "$0")" && pwd)
F=$(realpath "$1") && P=$(realpath "$2") || exit 2
shift 2
W=$(mktemp -d) || exit 2
trap 'rm -rf "$W"' EXIT
export FTLC_NOCACHE=1
: > "$W/e.c"
: > "$W/e.cpp"
"$F" -E -dM "$W/e.c" > "$W/predef.c" || exit 2
"$F" -E -dM "$W/e.cpp" > "$W/predef.cpp" || exit 2
# the intrinsic macros: what -dM adds to the predefined ones for a unit that includes an x86 header
printf '#include <immintrin.h>\n' > "$W/i.c"
printf '#include <immintrin.h>\n' > "$W/i.cpp"
"$F" -E -dM "$W/i.c" | grep -vxF -f "$W/predef.c" > "$W/intr.c" || exit 2
"$F" -E -dM "$W/i.cpp" | grep -vxF -f "$W/predef.cpp" > "$W/intr.cpp" || exit 2
if [ $# = 0 ]; then cd "$D/tests" || exit 2; set -- *.c *.cpp; fi
same=0
differ=0
for f in "$@"; do
  [ -f "$f" ] || continue
  case $f in *.c | *.h) pre=$W/predef.c intr=$W/intr.c ;; *) pre=$W/predef.cpp intr=$W/intr.cpp ;; esac
  if ! timeout 20 "$F" -E -I"${INC:-inc}" "$f" > "$W/want" 2> /dev/null; then echo "SKIP $f (ftlc fails)"; continue; fi
  timeout 20 "$P" --predef "$pre" --intrinsics "$intr" -I "${INC:-inc}" "$f" > "$W/got" 2> "$W/err"
  rc=$?
  if [ $rc = 0 ] && cmp -s "$W/want" "$W/got"; then
    same=$((same + 1))
  else
    differ=$((differ + 1))
    echo "DIFF $f (exit $rc) $(head -c 200 "$W/err")"
    [ -z "$VERBOSE" ] || diff "$W/want" "$W/got" | head -20
  fi
done
echo "same: $same, different: $differ"
[ $differ = 0 ]
