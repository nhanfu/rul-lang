#!/bin/sh
# rux/check_sched.sh: the deterministic scheduler of `rul test @sched` (doc/design/rux-test.md, section 10, and the gate
# of X4). Needs rux/build (bootstrap) and python3.
R=$(cd "$(dirname "$0")/.." && pwd)
B=$R/rux/build
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
pass=0; fail=0
ok() { pass=$((pass+1)); }
bad() { echo "FAIL $1"; fail=$((fail+1)); }

python3 -I "$R/rux/rt/blob.py" --check > "$W/blob" && ok || bad "the runtime bytes in the backend are not the ones of sys.S: $(cat "$W/blob")"

"$B/rul" test "$R/rux/tests/rux/sched_order.rux" > "$W/good" 2>&1 && ok || bad "sched_order.rux: $(grep -m 3 -A2 FAIL "$W/good")"

# a test that depends on the order between two senders, which is not promised
cat > "$W/between.rux" <<'RUX'
cap auto

chan q: cap 2 kind i64

worker fn one() -> i64 {
  send(q, 1)
  return 0
}

worker fn two() -> i64 {
  send(q, 2)
  return 0
}

test "the first sender arrives first" @sched {
  let io = io_threaded()
  let fa = io_async(io, one)
  let fb = io_async(io, two)
  let s1 = recv(q)
  let first = recv_val(q)
  let s2 = recv(q)
  let second = recv_val(q)
  io_await(io, fa)
  io_await(io, fb)
  expect_eq(first * 10 + second, 12)
}
RUX
cd "$W" || exit 2
"$B/rul" test between.rux > first 2>&1 && bad "no schedule of 50 fails the order between two senders" || ok
grep -q 'expect_eq got 21, want 12' first && ok || bad "the failure is not the order: $(cat first)"
T=$(sed -n 's/^ *replay with: .* --replay \(t1[.0-9a-f]*\)$/\1/p' first)
[ -n "$T" ] && ok || bad "no --replay in the report"
"$B/rul" test between.rux --replay "$T" > replay 2>&1
grep -q 'expect_eq got 21, want 12' replay && ok || bad "--replay $T does not run the failing schedule: $(cat replay)"
n=0; same=0
while [ $n -lt 100 ]; do
  "$B/rul" test between.rux --replay "$T" > again 2>&1
  cmp -s again replay && same=$((same+1))
  n=$((n+1))
done
[ $same = 100 ] && ok || bad "the same tape gave the same run only $same times of 100"
"$B/rul" test between.rux > second 2>&1
cmp -s first second && ok || bad "two runs of the test give different reports"
"$B/rul" test between.rux --replay t1 > plain 2>&1 && ok || bad "the empty tape switches the order: $(cat plain)"

# a build without --sched does not get the scheduler
cat > main.rux <<'RUX'
cap auto

chan q: cap 1 kind i64

worker fn one() -> i64 {
  send(q, 1)
  return 0
}

entry fn main() -> i64 {
  let a = spawn(one)
  let s = recv(q)
  return s + join(a)
}
RUX
"$B/rux" < main.rux > p.rul 2> err && "$B/asm" < p.rul > p.rl && "$B/vfy" < p.rl > p.vrl && "$B/x64" < p.vrl > plain.bin && "$B/x64" --sched < p.vrl > sched.bin || bad "the channel program does not build: $(head -n 3 err)"
python3 -I - "$R/rux/x6/pe.rux" plain.bin sched.bin <<'PY' && ok || bad "the scheduler is in the wrong builds"
import re, sys
s = re.search(r'^K_RTSCHED = "((?:\\x[0-9a-f]{2})+)"', open(sys.argv[1]).read(), re.M).group(1)
b = bytes.fromhex(s.replace("\\x", ""))
sys.exit(0 if b not in open(sys.argv[2], "rb").read() and b in open(sys.argv[3], "rb").read() else 1)
PY

echo "scheduler tests: pass=$pass fail=$fail"
[ $fail -eq 0 ]
