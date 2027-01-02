#!/bin/sh
# rux/check_overflow.sh: `x64 --overflow-trap` (doc/design/overflow.md): an i64 `+ - *` that does not fit stops with
# trap 79; `wrapping_*` and u64 arithmetic do not, and their values are never given to a checked operation.
# Without the flag nothing stops. Usage: rux/check_overflow.sh (after rux/bootstrap.sh)
R=$(cd "$(dirname "$0")/.." && pwd)
B=$R/rux/build
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
# sys_argc() is 0 here: the sums below are not constants, so nothing is folded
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
run() { # run NAME FLAG WANT: build NAME.rux, with FLAG to x64, and compare the exit code
  if ! "$B/rux" "$1.rux" < "$W/$1.rux" > "$W/$1.rul" 2> "$W/err" || ! "$B/asm" < "$W/$1.rul" > "$W/$1.rl" ||
    ! "$B/vfy" < "$W/$1.rl" > "$W/$1.vrl" 2> "$W/err" || ! "$B/x64" $2 < "$W/$1.vrl" > "$W/$1"; then
    echo "FAIL $1 $2: does not build: $(head -n 1 "$W/err")"; fail=$((fail + 1)); return
  fi
  chmod +x "$W/$1"; "$W/$1"; got=$?
  if [ $got = "$3" ]; then pass=$((pass + 1)); else echo "FAIL $1 $2: exit $got, want $3"; fail=$((fail + 1)); fi
}
run wrap --overflow-trap 15
run wrap "" 15
run add --overflow-trap 79
run add "" 3
run mul --overflow-trap 79
run two --overflow-trap 46
run two "" 46
echo "overflow: pass=$pass fail=$fail"
[ $fail = 0 ]
