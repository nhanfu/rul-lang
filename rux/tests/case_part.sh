#!/bin/sh
# rux/tests/case_part.sh FILE SECTION: print a section (ast, rul, absent, stdin, stdout, stderr) of the `# case` block at
# the end of FILE, as the file beside the test that it stands for held it (doc/design/rux-test.md, section 6.2).
# For the scripts that read one expected text of a case; `rul test` reads the block itself (rux/cl/rcase.rux).
awk -v want="$2" '
  { line[NR] = $0 }
  $0 == "# case" { start = NR }
  END {
    if (!start) exit 1
    for (i = start + 1; i <= NR; i++) {
      if (line[i] == "# noeol") noeol = 1
      if (substr(line[i], 1, 6) == "# --- ") { sec = substr(line[i], 7); continue }
      if (sec != want) continue
      found = 1
      t = (line[i] == "#") ? "" : substr(line[i], 3)
      if (n++) printf "\n"
      printf "%s", t
    }
    if (n && !(want == "stdout" && noeol)) printf "\n"
    if (!found) exit 1
  }' "$1"
