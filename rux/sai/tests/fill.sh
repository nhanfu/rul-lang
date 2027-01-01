#!/bin/sh
# Offline check of the fill step of spc.py: a stand-in "claude" answers with a fill block, the
# pre-compiler (built here) writes the program. No model is called. Usage: sh rux/sai/tests/fill.sh
set -u
TESTS=$(cd "$(dirname "$0")" && pwd)
SAI=$(cd "$TESTS/.." && pwd)
tmp=$(mktemp -d) || exit 1
trap 'rm -rf "$tmp"' EXIT
fails=0
mkdir "$tmp/bin" "$tmp/w" "$tmp/cache"
cp "$TESTS/digits.sp" "$TESTS/digits.expect" "$tmp/w/"
{
  sed -n '/^ *return ai /s/^ *return ai /fill /p' "$tmp/w/digits.sp"
  echo '    let d = 1'
  echo '    let m = n'
  echo '    while m >= 10'
  echo '        set m = m / 10'
  echo '        increase d by 1'
  echo '    return d'
} > "$tmp/answer"
printf '#!/bin/sh\ncat > /dev/null\ncat "%s"\n' "$tmp/answer" > "$tmp/bin/claude"
chmod +x "$tmp/bin/claude"

run() {
  PATH="$tmp/bin:$PATH" TMPDIR="$tmp/cache" python3 "$SAI/spc.py" "$tmp/w/digits.sp" 2>&1
}

expect() {
  if grep -q "$2" "$tmp/out"; then echo "ok $1"; else echo "FAIL $1"; cat "$tmp/out"; fails=$((fails + 1)); fi
}

run > "$tmp/out"; expect "fill written, program by sp" 'wrote digits.fill'
run > "$tmp/out"; expect "kept without a call" 'claude calls: 0'
rm "$tmp/w/digits.rux"
run > "$tmp/out"; expect "fill reused without a call" 'claude calls: 0'
echo "# edited" >> "$tmp/w/digits.fill"
if python3 "$SAI/spc.py" --check "$tmp/w/digits.rux" > "$tmp/out" 2>&1; then
  echo "FAIL stale fill accepted"; fails=$((fails + 1))
else
  expect "a changed fill is stale" 'digits.fill has changed'
fi

if [ "$fails" -eq 0 ]; then echo "all fill checks pass"; exit 0; fi
echo "$fails fill check(s) failed"; exit 1
