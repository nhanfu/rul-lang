#!/bin/sh
# run.sh [-v] [-s] [FTLC] [PP]: compare the Rux preprocessor PP with `FTLC -E` on every .c and .cpp of this directory
# (the headers of inc/ are only included). FTLC defaults to $FTLC, PP to rux/build/ruxc's build of pp.rux (built here
# into $TMPDIR when PP is not given). -v prints the diff of each disagreement; -s also runs the open-source headers
# listed in system.txt (read only, under /usr/include). Each file is in one of these kinds:
#   same        both succeed, the output is byte for byte the same
#   diff        both succeed, the output differs
#   ftlc-error  FTLC fails, PP succeeds (PP accepts what FTLC rejects)
#   pp-error    FTLC succeeds, PP fails (PP rejects what FTLC accepts)
#   both-error  both fail (not a disagreement)
# Exit status 0 when there is no diff, ftlc-error or pp-error.
D=$(cd "$(dirname "$0")" && pwd)
R=$(cd "$D/../../../.." && pwd)
V=; SYS=
while [ $# -gt 0 ]; do
  case $1 in
    -v) V=1; shift ;;
    -s) SYS=1; shift ;;
    *) break ;;
  esac
done
F=${1:-${FTLC:-}}
[ -n "$F" ] || { echo "run.sh: give the FTLC binary as the first argument or in FTLC" >&2; exit 2; }
F=$(realpath "$F") || exit 2
W=$(mktemp -d "${TMPDIR:-/tmp}/ppcorpus.XXXXXX") || exit 2
trap 'rm -rf "$W"' EXIT
if [ -n "$2" ]; then
  P=$(realpath "$2") || exit 2
else
  P=$W/pp
  timeout 600 "$R/rux/build/ruxc" --lib="$R/examples/ftlc/pp" "$R/examples/ftlc/pp/pp.rux" "$P" || { echo "run.sh: building pp.rux failed" >&2; exit 2; }
fi
export FTLC_NOCACHE=1
: > "$W/e.c"; : > "$W/e.cpp"
"$F" -E -dM "$W/e.c" > "$W/predef.c" || exit 2
"$F" -E -dM "$W/e.cpp" > "$W/predef.cpp" || exit 2
# the intrinsic macros of an x86 unit (see check.sh)
printf '#include <immintrin.h>\n' > "$W/i.c"; printf '#include <immintrin.h>\n' > "$W/i.cpp"
"$F" -E -dM "$W/i.c" | grep -vxF -f "$W/predef.c" > "$W/intr.c" || exit 2
"$F" -E -dM "$W/i.cpp" | grep -vxF -f "$W/predef.cpp" > "$W/intr.cpp" || exit 2

# one file: $1 = file, $2 = the -I list (words); prints the kind on stdout
check_one() {
  f=$1; shift
  case $f in *.c | *.h) pre=$W/predef.c intr=$W/intr.c ;; *) pre=$W/predef.cpp intr=$W/intr.cpp ;; esac
  rm -f "$W/want" "$W/got"
  timeout 20 "$F" -E "$@" "$f" > "$W/want" 2> /dev/null; fr=$?
  timeout 20 "$P" --predef "$pre" --intrinsics "$intr" --cwd "$PWD" "$@" "$f" > "$W/got" 2> "$W/err"; pr=$?
  if [ $fr != 0 ] && [ $pr != 0 ]; then echo both-error
  elif [ $fr != 0 ]; then echo ftlc-error
  elif [ $pr != 0 ]; then echo pp-error
  elif cmp -s "$W/want" "$W/got"; then echo same
  else echo diff
  fi
}

counts=$W/counts
: > "$counts"
report() {
  kind=$1; f=$2
  echo "$kind $f" >> "$counts"
  if [ "$kind" != same ] && [ "$kind" != both-error ]; then
    echo "$kind $f"
    if [ -n "$V" ]; then
      case $kind in
        diff) diff "$W/want" "$W/got" | head -20 ;;
        pp-error) head -c 300 "$W/err"; echo ;;
      esac
    fi
  fi
}

cd "$D" || exit 2
for f in *.c *.cpp; do
  [ -f "$f" ] || continue
  k=$(check_one "$f" -I inc)
  report "$k" "$f"
done

# chain/main.c searches chain/a and then chain/b, so chain/a/x.h reaches chain/b/x.h by #include_next
k=$(check_one chain/main.c -I chain/a -I chain/b)
report "$k" "chain/main.c"

if [ -n "$SYS" ]; then
  while read -r p extra; do
    case $p in ''|'#'*) continue ;; esac
    [ -f "$p" ] || { echo "missing $p" >&2; continue; }
    k=$(check_one "$p" -I /usr/include -I /usr/include/x86_64-linux-gnu -I /usr/include/c++/15 -I /usr/include/x86_64-linux-gnu/c++/15 $extra)
    report "$k" "sys:$p"
  done < "$D/system.txt"
fi

echo "summary:"
for k in same diff ftlc-error pp-error both-error; do
  printf '  %-12s %s\n' "$k" "$(awk -v k="$k" '$1==k' "$counts" | wc -l)"
done
echo "  total        $(wc -l < "$counts")"
[ "$(awk '$1=="diff"||$1=="ftlc-error"||$1=="pp-error"' "$counts" | wc -l)" = 0 ]
