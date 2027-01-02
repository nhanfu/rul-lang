#!/bin/sh
# rux/check_rul_test.sh: `rul test` itself (doc/design/rux-test.md, step S2). The fixtures in rux/tests/ruxtest/fixtures
# pass, fail and stop in each way that `rul test` reports (section 5.4), and three are cases (section 6); most of them fail on purpose, so the report of
# `rul test` on them must be exactly the text below, with exit code 1. `rul test` leaves a directory named `fixtures`
# out when it searches, so these files run only when they are named.
R=$(cd "$(dirname "$0")/.." && pwd)
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
cd "$R" || exit 2
rux/build/rul test rux/tests/ruxtest/fixtures/basic.rux rux/tests/ruxtest/fixtures/broken.rux rux/tests/ruxtest/fixtures/proved.rux \
  rux/tests/ruxtest/fixtures/unproved.rux rux/tests/ruxtest/fixtures/case_refuse.rux rux/tests/ruxtest/fixtures/case_wrong.rux \
  rux/tests/ruxtest/fixtures/case_badkey.rux rux/tests/ruxtest/fixtures/prop.rux > "$W/got" 2>&1
code=$?
cat > "$W/want" <<'END'
rux/tests/ruxtest/fixtures/basic.rux
  ok    expect_eq that holds
  FAIL  expect_eq that is false: rux/tests/ruxtest/fixtures/basic.rux:24: expect_eq got 4, want 5
  FAIL  expect that is false stops the test at that line: rux/tests/ruxtest/fixtures/basic.rux:28: expect failed
  FAIL  a negative value is printed with its sign: rux/tests/ruxtest/fixtures/basic.rux:33: expect_eq got -8, want 8
  ok    regions start at zero in every test
  ok    regions start at zero again
  ok    division by zero is trap 72
  FAIL  a trap without @exit fails: trap 72
        trap 72: integer division by zero, or the least i64 divided by -1
  ok    sys_exit with @exit passes
  FAIL  sys_exit without @exit fails: ended with exit code 6
  FAIL  @exit wants an end that does not come: ended normally, @exit wants 3
  skip  a skipped test does not run
  FAIL  an index out of range stops the test: trap 71
        trap 71: index out of range
rux/tests/ruxtest/fixtures/broken.rux
  FAIL  the tests do not build:
        broken.rux:4:13: unknown function `nothing`
rux/tests/ruxtest/fixtures/proved.rux
  ok    an index after expect is proved
rux/tests/ruxtest/fixtures/unproved.rux
  FAIL  an index that is not proved: the proof kernel does not accept the @proved tests:
        error: index `k` may be out of range for `tab` (length 8)
          --> unproved.rux:8:7
           | cannot show 0 <= k < 8
           = help: add a guard `if k < 8 { ... }` or `requires 0 <= k && k < 8`
        error: index `k` may be out of range for `tab` (length 8)
          --> unproved.rux:8:7
           | cannot show 0 <= k < 8
           = help: add a guard `if k < 8 { ... }` or `requires 0 <= k && k < 8`
        error: index `k` may be out of range for `tab` (length 8)
          --> unproved.rux:9:17
           | cannot show 0 <= k < 8
           = help: add a guard `if k < 8 { ... }` or `requires 0 <= k && k < 8`
        error: index `k` may be out of range for `tab` (length 8)
          --> unproved.rux:9:17
           | cannot show 0 <= k < 8
           = help: add a guard `if k < 8 { ... }` or `requires 0 <= k && k < 8`
  ok    a test without @proved in the same file
rux/tests/ruxtest/fixtures/case_refuse.rux
  ok    case
rux/tests/ruxtest/fixtures/case_wrong.rux
  FAIL  case: exit code 7
rux/tests/ruxtest/fixtures/case_badkey.rux
  FAIL  case: the `# case` block has an unknown key or section: line 8
rux/tests/ruxtest/fixtures/prop.rux
  ok    up4 gives a multiple of four
  FAIL  up4 is the next multiple: rux/tests/ruxtest/fixtures/prop.rux:20: expect failed
        after 3 cases, shrunk in 21 runs to: gen 0..100 = 12
        replay with: rul test rux/tests/ruxtest/fixtures/prop.rux --filter 'up4 is the next multiple' --replay t1.c
  ok    a sum of two is proved
10 passed, 12 failed, 1 skipped
END
fail=0
[ $code = 1 ] || { echo "FAIL rul test ended with $code, not 1"; fail=1; }
cmp -s "$W/got" "$W/want" || { echo "FAIL the report of rul test differs:"; diff "$W/want" "$W/got" | head -n 40; fail=1; }
# --filter keeps the tests whose name has the text
rux/build/rul test rux/tests/ruxtest/fixtures/basic.rux --filter "start at zero" > "$W/got" 2>&1
code=$?
printf '%s\n' rux/tests/ruxtest/fixtures/basic.rux '  ok    regions start at zero in every test' '  ok    regions start at zero again' \
  '2 passed, 0 failed, 0 skipped' > "$W/want"
[ $code = 0 ] || { echo "FAIL rul test --filter ended with $code, not 0"; fail=1; }
cmp -s "$W/got" "$W/want" || { echo "FAIL the report of rul test --filter differs:"; diff "$W/want" "$W/got" | head -n 20; fail=1; }
# --replay runs the one tape of a failed property
rux/build/rul test rux/tests/ruxtest/fixtures/prop.rux --filter "next multiple" --replay t1.c > "$W/got" 2>&1
code=$?
printf '%s\n' rux/tests/ruxtest/fixtures/prop.rux '  FAIL  up4 is the next multiple: rux/tests/ruxtest/fixtures/prop.rux:20: expect failed' \
  '0 passed, 1 failed, 0 skipped' > "$W/want"
[ $code = 1 ] || { echo "FAIL rul test --replay ended with $code, not 1"; fail=1; }
cmp -s "$W/got" "$W/want" || { echo "FAIL the report of rul test --replay differs:"; diff "$W/want" "$W/got" | head -n 20; fail=1; }
# a search of a directory leaves `fixtures` out
mkdir -p "$W/d/fixtures"
cp rux/tests/ruxtest/fixtures/basic.rux "$W/d/fixtures/"
rux/build/rul test "$W/d" > "$W/got" 2>&1
[ $? = 1 ] && grep -q 'no file with a `test` block' "$W/got" || { echo "FAIL rul test searched a fixtures directory"; fail=1; }
[ $fail = 0 ] && echo "rul test: ok"
[ $fail = 0 ]
