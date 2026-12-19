#!/bin/sh
# selfhost/check_rux_comments.sh: the Rux source of every cut-over tool keeps all the comment lines of the Rul text it
# replaced (git history: commit cf5a727, and 05356dc for rux.rul). Per file it prints the lines and the comment lines
# old and new, and the converted ops; it fails when a comment line of the old text is missing from the new source.
# Usage: selfhost/check_rux_comments.sh
S=$(cd "$(dirname "$0")" && pwd)
export LC_ALL=C
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
fail=0
printf '%-18s %8s %8s %8s %8s %6s %6s %6s %6s\n' file old_lines new_lines old_cmt new_cmt op_ st_ un_ nd_
while read -r ref old new; do
  git -C "$S" show "$ref:selfhost/$old" > "$T/old" 2>/dev/null || { echo "check_rux_comments: no $old at $ref"; fail=1; continue; }
  grep '^ *#' "$T/old" | sed 's/^ *//' | sort > "$T/a"
  grep '^ *#' "$S/$new" | sed 's/^ *//' | sort > "$T/b"
  lost=$(comm -23 "$T/a" "$T/b" | wc -l)
  oc=$(wc -l < "$T/a"); nc=$(wc -l < "$T/b")
  printf '%-18s %8s %8s %8s %8s %6s %6s %6s %6s\n' "$new" "$(wc -l < "$T/old")" "$(wc -l < "$S/$new")" "$oc" "$nc" \
    "$(grep -c 'op_' "$S/$new")" "$(grep -c 'st_' "$S/$new")" "$(grep -c 'un_' "$S/$new")" "$(grep -c 'nd_' "$S/$new")"
  if [ "$lost" -ne 0 ] || [ "$nc" -lt "$oc" ]; then
    echo "check_rux_comments: $new lost $lost comment lines of $old"; comm -23 "$T/a" "$T/b" | head -5; fail=1
  fi
done <<LIST
cf5a727 vfy.rul vfy.rux
cf5a727 asm.rul asm.rux
cf5a727 x64.rul x64.rux
cf5a727 cli.rul cli.rux
cf5a727 aarch64.rul aarch64.rux
cf5a727 tier0/tier0.rul tier0/tier0.rux
cf5a727 tools/graph/graph.rul tools/graph/graph.rux
05356dc rux.rul rux.rux
LIST
[ "$fail" -eq 0 ] && echo "rux comments: ok" || { echo "rux comments: FAIL"; exit 1; }
