#!/bin/sh
# rux/whole.sh FILE: the text of FILE with each `part DIR.NAME` line replaced by the text of DIR/NAME.rux beside FILE
# (doc/design/module-state.md). It is the one file that rux reads, so a test that edits the source of a split program
# (a mutation of rux/rux.rux, for example) edits this text and compiles it alone.
d=$(dirname "$1")
awk -v d="$d" '
/^part [A-Za-z_][A-Za-z0-9_]*\.[A-Za-z_][A-Za-z0-9_]*[ \t]*$/ {
  split($2, a, "."); f = d "/" a[1] "/" a[2] ".rux"
  n = 0
  while ((getline l < f) > 0) { print l; n++ }
  close(f)
  if (n == 0) { print "rux/whole.sh: no part " f > "/dev/stderr"; exit 1 }
  next
}
{ print }' "$1"
