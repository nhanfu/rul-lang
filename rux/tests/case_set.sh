#!/bin/sh
# rux/tests/case_set.sh FILE SECTION < TEXT: put TEXT as a section (stdout, stderr, ...) of the `# case` block at the end of
# FILE, in place of the text it held (doc/design/rux-test.md, section 6.2). The section must be in the block already, so
# that the order of the block stays the one of `rul test --bless`. TEXT must end with a line end (`noeol` is not set here).
# For scripts that make an expected text with another tool, such as rux/tests/rux/zigref/gen.sh; case_part.sh reads one.
f=$1; s=$2
T=$(mktemp)
trap 'rm -f "$T" "$T.new"' EXIT
cat > "$T"
if [ -s "$T" ] && [ "$(tail -c 1 "$T" | od -An -c | tr -d ' ')" != '\n' ]; then echo "case_set: the text for $s of $f has no last line end" >&2; exit 1; fi
awk -v want="$s" -v tf="$T" '
  { line[NR] = $0 }
  $0 == "# case" { start = NR }
  END {
    if (!start) { print "case_set: no # case block in " FILENAME > "/dev/stderr"; exit 1 }
    for (i = 1; i <= NR; i++) {
      if (i > start && substr(line[i], 1, 6) == "# --- ") sec = substr(line[i], 7)
      if (i > start && sec == want && line[i] != "# --- " want) continue
      print line[i]
      if (i > start && line[i] == "# --- " want) {
        done = 1
        while ((getline t < tf) > 0) print (t == "" ? "#" : "# " t)
      }
    }
    if (!done) { print "case_set: no section " want " in the # case block of " FILENAME > "/dev/stderr"; exit 1 }
  }' "$f" > "$T.new" && cat "$T.new" > "$f"
