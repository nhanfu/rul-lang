#!/bin/sh
# rux/check_test_drop.sh: a `test` block does not change a normal build (doc/design/rux-test.md, section 3.3, gate of S1).
# Every program of rux/tests/rux that rux accepts, and every module of stdlib/zig and rux/rux/lib (with --module), is
# lowered twice: as it is, and with a `test` block added at its end. The two outputs must be the same bytes.
R=$(cd "$(dirname "$0")/.." && pwd)
B=$R/rux/build
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
rux() { "$B/rux" "$@" "--lib=$R/stdlib" "--lib=$R/rux/rux" "--lib=$R"; }
n=0; bad=0
one() { # one DIR FILE [FLAG]
  f=$2
  (cd "$1" && rux "$f" $3 < "$f") > "$W/a" 2> /dev/null || return 0
  { cat "$1/$f"; printf '\ntest "added by check_test_drop" @proved {\n  expect_eq(1 + 1, 2)\n  expect(0 < 1)\n}\n'; } > "$W/src"
  if ! (cd "$1" && rux "$f" $3 < "$W/src") > "$W/b" 2> "$W/e"; then echo "FAIL $1/$f: rux refuses it with a test block: $(head -n 1 "$W/e")"; bad=$((bad+1))
  elif ! cmp -s "$W/a" "$W/b"; then echo "FAIL $1/$f: the output changes"; bad=$((bad+1)); fi
  n=$((n+1))
}
for f in $(cd "$R/rux/tests/rux" && ls *.rux); do
  # the `args` key of the `# case` block of the test (doc/design/rux-test.md, section 6.2)
  xa=$(sed -n 's/^# args: //p' "$R/rux/tests/rux/$f")
  one "$R/rux/tests/rux" "$f" "$xa"
done
for d in "$R/stdlib/zig" "$R/rux/rux/lib"; do
  for f in $(cd "$d" && ls *.rux); do one "$d" "$f" --module; done
done
echo "test drop: $n files, $bad changed"
[ $bad -eq 0 ]
