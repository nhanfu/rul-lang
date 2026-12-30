#!/bin/sh
# rux/check_rux_coverage.sh: doc/design/rux-coverage.md must name every opcode of asm/opcodes.txt, and every row must name a test
# that really contains the construct. A test is NAME (the rul section of rux/tests/rux/NAME.rux, or NAME.hand.rul) or corpus:PATH (a Rul program of the corpus, documented without a Rux form).
R=$(cd "$(dirname "$0")/.." && pwd)
S=$R/rux
DOC=$S/../doc/design/rux-coverage.md
cd "$R" || exit 1
bad=0
fail() { echo "FAIL $1"; bad=$((bad+1)); }
for op in $(awk '{print $1}' "$S/asm/opcodes.txt"); do
  n=$(grep -c "^| $op |" "$DOC")
  [ "$n" -eq 1 ] || fail "opcode $op has $n rows in rux-coverage.md"
done
awk -F'|' '/^## Directives/ { exit } /^\| [A-Za-z0-9]+ \| .* \| .* \|$/ && NF == 5 && !/^\| Opcode/ { gsub(/ /, "", $2); print $2 }' "$DOC" | while read -r op; do
  grep -q "^$op " "$S/asm/opcodes.txt" || echo "FAIL row $op is not an opcode"
done | sed 's/^/ /' | tee "${TMPDIR:-$S/build}/cov_rows.$$" > /dev/null
[ -s "${TMPDIR:-$S/build}/cov_rows.$$" ] && { cat "${TMPDIR:-$S/build}/cov_rows.$$"; bad=$((bad+1)); }
rm -f "${TMPDIR:-$S/build}/cov_rows.$$"
CW=$(mktemp -d)
trap 'rm -rf "$CW"' EXIT
# file_of(TEST): the Rul text of a test: the rul section of its `# case` block (doc/design/rux-test.md, section 6), or its
# hand-written source NAME.hand.rul
file_of() {
  case "$1" in
    corpus:*) echo "${1#corpus:}" ;;
    *) if [ -f "rux/tests/rux/$1.hand.rul" ]; then echo "rux/tests/rux/$1.hand.rul"
       elif sh rux/tests/case_part.sh "rux/tests/rux/$1.rux" rul > "$CW/$1.rul" 2> /dev/null; then echo "$CW/$1.rul"
       else echo "rux/tests/rux/$1.rul"; fi ;;
  esac
}
nof=$(awk '/^## Documented without a Rux form/ { f = 1; next } /^## / { f = 0 } f && /^\| / && !/^\| Row/ && !/^\|---/ { split($0, a, "|"); gsub(/^ +| +$/, "", a[2]); print a[2] }' "$DOC")
ndoc=0
rows=0
section=""
while IFS= read -r line; do
  case "$line" in
    "## Opcodes"*) section=op; continue ;;
    "## Directives"*) section=dir; continue ;;
    "## Proof rules"*) section=rule; continue ;;
    "## "*) section=""; continue ;;
  esac
  case "$line" in "| "*) ;; *) continue ;; esac
  case "$line" in "| Opcode"*|"| Directive"*|"| Rule"*|"|---"*) continue ;; esac
  [ -n "$section" ] || continue
  rows=$((rows+1))
  if [ "$section" = op ]; then
    name=$(echo "$line" | awk -F'|' '{gsub(/^ +| +$/, "", $2); print $2}')
    form=$(echo "$line" | awk -F'|' '{gsub(/^ +| +$/, "", $3); print $3}')
    test=$(echo "$line" | awk -F'|' '{gsub(/^ +| +$/, "", $4); print $4}')
    needle=""
  else
    name=$(echo "$line" | awk -F'|' '{gsub(/^ +| +$/, "", $2); print $2}')
    needle=$(echo "$line" | awk -F'|' '{gsub(/^ +| +$/, "", $3); gsub(/`/, "", $3); print $3}')
    form=$(echo "$line" | awk -F'|' '{gsub(/^ +| +$/, "", $4); print $4}')
    test=$(echo "$line" | awk -F'|' '{gsub(/^ +| +$/, "", $5); print $5}')
  fi
  [ -n "$form" ] || { fail "$section $name: no Rux form"; continue; }
  [ -n "$test" ] && [ "$test" != MISSING ] || { fail "$section $name: no test"; continue; }
  f=$(file_of "$test")
  [ -f "$f" ] || { fail "$section $name: $f does not exist"; continue; }
  if echo "$nof" | grep -qx "$name"; then
    ndoc=$((ndoc+1))
  else
    case "$test" in
      corpus:*) fail "$section $name: a corpus test needs a row in 'Documented without a Rux form'" ;;
      *) grep -Eq 'asm \{|\b(op|st|un|nd)_[A-Z]' "$S/tests/rux/$test.rux" && fail "$section $name: test $test uses asm { } or a raw op form" ;;
    esac
  fi
  if [ "$section" = op ]; then
    case "$name" in
      LocalGet|LocalSet) grep -q 'local %' "$f" || fail "op $name: $f has no local" ;;
      *) grep -Eq "(^|=|node)[[:space:]]*$name([[:space:]]|\$)" "$f" || fail "op $name: $f does not contain it" ;;
    esac
  else
    grep -Eq -- "$needle" "$f" || fail "$section $name: $f does not contain $needle"
  fi
done < "$DOC"
echo "rux coverage: rows=$rows documented_no_form=$ndoc fail=$bad"
[ $bad -eq 0 ]
