#!/bin/sh
# rux/check_overflow.sh: `x64 --overflow-trap` (doc/design/overflow.md): an i64 `+ - *` that does not fit stops with
# trap 79; `wrapping_*` and u64 arithmetic do not, and their values are never given to a checked operation.
# A check is dropped only where the result cannot overflow (x6/orange).
# Without the flag nothing stops. Usage: rux/check_overflow.sh (after rux/bootstrap.sh)
R=$(cd "$(dirname "$0")/.." && pwd)
B=$R/rux/build
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
# sys_argc() is 0 here: the sums below are not constants, so nothing is folded. An exit code is at most 63
pass=0; fail=0
cat > "$W/wrap.rux" <<'RUX'
cap STDIO | DIVERGE

entry fn main() -> i64 {
  var a = sys_argc() + 9223372036854775807
  var x = u64(9223372036854775807)
  var h = 0
  var i = 0
  while i < 5 {
    h = wrapping_mul(wrapping_add(h, i), 6364136223846793005)
    i = i + 1
  }
  var t = i64(wrapping_add(a, 1) < 0) + i64(x + u64(a) > x) * 2 + i64(wrapping_sub(0 - 2, a) > 0) * 4 + i64(h != 0) * 8
  sys_exit(t)
  return 0
}
RUX
# the checked a + 5 and a * 3 follow the same operations, wrapping: a shared value would lose the check
cat > "$W/add.rux" <<'RUX'
cap STDIO

entry fn main() -> i64 {
  var a = sys_argc() + 9223372036854775807
  var w = wrapping_add(a, 5)
  var c = a + 5
  sys_exit(i64(w < 0) + i64(c < 0) * 2)
  return 0
}
RUX
# two wrapping operations on the same values must stay two: x6/oguard reuses a value by a key made of its flags
cat > "$W/two.rux" <<'RUX'
cap STDIO

fn f(y: i64, z: i64) -> i64 {
  return wrapping_sub(y, z) + wrapping_add(y, z)
}

entry fn main() -> i64 {
  sys_exit(f(sys_argc() - 9, sys_argc() - 84) & 63)
  return 0
}
RUX
sed 's/wrapping_add(a, 5)/wrapping_mul(a, 3)/; s/c = a + 5/c = a * 3/' "$W/add.rux" > "$W/mul.rux"
# step O4 drops the checks that cannot fail; these must stay: a counter that starts near the end, and a branch that
# leaves room for 1 but not for 2
cat > "$W/loop.rux" <<'RUX'
cap STDIO | DIVERGE

entry fn main() -> i64 {
  var i = sys_argc() + 9223372036854775800
  var n = 0
  while 0 < i {
    i = i + 3
    n = n + 1
  }
  sys_exit(n)
  return 0
}
RUX
cat > "$W/edge.rux" <<'RUX'
cap STDIO

entry fn main() -> i64 {
  let x = sys_argc() + 9223372036854775806
  var y = 0
  if x < 9223372036854775807 {
    y = x + 1
  }
  if y < 9223372036854775807 {
    sys_exit(1)
  } else {
    if x < 9223372036854775807 {
      y = x + 2
    }
  }
  sys_exit(i64(y < 0) + 2)
  return 0
}
RUX
# a checked p + 1 and one without a check name the same element: a store by one is seen by a load by the other
cat > "$W/elem.rux" <<'RUX'
cap STDIO

arena a: i64 slot 0 min 16 max 16

fn f(p: i64) -> i64 {
  let r = p + 1
  a[p] = 0
  let s = p + 1
  let before = a[s]
  a[r] = 9
  return a[s] + before
}

entry fn main() -> i64 {
  sys_exit(f(sys_argc()))
  return 0
}
RUX
# a check after a wrapping step is not moved to the value the wrapping step started from: no trap here
cat > "$W/chain.rux" <<'RUX'
cap STDIO

arena p: i64 slot 0 min 4 max 4

fn f(x: i64) -> i64 {
  let w = wrapping_add(x, 5)
  let c = w + 10
  return i64(c < 0)
}

entry fn main() -> i64 {
  p[0] = sys_argc() + 9223372036854775807
  sys_exit(f(p[0]))
  return 0
}
RUX
run() { # run NAME FLAG WANT: build NAME.rux, with FLAG to x64, and compare the exit code
  if ! "$B/rux" "$1.rux" < "$W/$1.rux" > "$W/$1.rul" 2> "$W/err" || ! "$B/asm" < "$W/$1.rul" > "$W/$1.rl" ||
    ! "$B/vfy" < "$W/$1.rl" > "$W/$1.vrl" 2> "$W/err" || ! "$B/x64" $2 < "$W/$1.vrl" > "$W/$1"; then
    echo "FAIL $1 $2: does not build: $(head -n 1 "$W/err")"; fail=$((fail + 1)); return
  fi
  chmod +x "$W/$1"; "$W/$1" 2> "$W/err"; got=$?
  if [ $got = "$3" ]; then pass=$((pass + 1)); else echo "FAIL $1 $2: exit $got, want $3"; fail=$((fail + 1)); fi
}
run wrap --overflow-trap 15
run wrap "" 15
run add --overflow-trap 79
run add "" 3
run mul --overflow-trap 79
run two --overflow-trap 46
run two "" 46
run add --overflow-trap 79
if grep -q '^trap 79: ' "$W/err"; then pass=$((pass + 1)); else echo "FAIL add: no line for trap 79"; fail=$((fail + 1)); fi
run loop --overflow-trap 79
run loop "" 3
run edge --overflow-trap 79
run edge "" 3
run elem --overflow-trap 9
run elem "" 9
run chain --overflow-trap 1
echo "overflow: pass=$pass fail=$fail"
[ $fail = 0 ]
