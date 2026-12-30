#!/bin/sh
# rux/check_lines.sh [ROOT]: the line limits of the .rux sources (master plan, sections 1.2 U3 and U6, and 2).
# - every .rux file: at most 2000 lines (decided by the user);
# - a new file in rux/proof/: at most 1500 lines (U3, answer (a), decision Q5 of crosskernel-and-cost.md);
# - rux/proof/oblig.rux, the kernel: at most 4000 lines, its own cap;
# - the files of rux/lines_exceptions.txt (one path per line, `#` starts a comment) have no limit until they are
#   split (section 2.4). A listed file that is gone or now within the limit is an error too, so the list only shrinks.
# The files are those that git tracks under ROOT (default: the repository of this script); without git, every .rux
# file outside .git.
R=${1:-$(cd "$(dirname "$0")/.." && pwd)}
cd "$R" || exit 2
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
if git rev-parse --is-inside-work-tree > /dev/null 2>&1; then
  git ls-files -- '*.rux' > "$W/files"
else
  find . -name .git -prune -o -name '*.rux' -type f -print | sed 's,^\./,,' > "$W/files"
fi
sed 's/#.*//; s/[[:space:]]*$//; /^$/d' rux/lines_exceptions.txt 2> /dev/null | sort -u > "$W/except"
limit() {
  case $1 in
    rux/proof/oblig.rux) echo 4000 ;;
    rux/proof/*) echo 1500 ;;
    *) echo 2000 ;;
  esac
}
bad=0
n=0
while IFS= read -r f; do
  [ -f "$f" ] || continue
  n=$((n + 1))
  lines=$(wc -l < "$f")
  max=$(limit "$f")
  if grep -qxF "$f" "$W/except"; then
    [ "$lines" -gt "$max" ] || { echo "FAIL $f: $lines lines, within its limit of $max, so it leaves rux/lines_exceptions.txt"; bad=$((bad + 1)); }
  elif [ "$lines" -gt "$max" ]; then
    echo "FAIL $f: $lines lines, over the limit of $max"
    bad=$((bad + 1))
  fi
done < "$W/files"
while IFS= read -r f; do
  grep -qxF "$f" "$W/files" || { echo "FAIL $f: listed in rux/lines_exceptions.txt, but there is no such .rux file"; bad=$((bad + 1)); }
done < "$W/except"
echo "line limits: files=$n exceptions=$(wc -l < "$W/except") fail=$bad"
[ "$bad" -eq 0 ]
