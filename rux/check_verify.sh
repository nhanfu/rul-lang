#!/bin/sh
# rux/check_verify.sh: the model checker packages/verify and its models of the runtime protocols (learn-from-blood E).
# Each model is PROVED as written, and VIOLATED (exit 2) with each known mutant. Every program is built by rulc with the
# proof, the package included. Then, with gdb, the real runtime against a wake-up that nobody sent. The other rows are the
# other strengths of an answer (BOUNDED, UNKNOWN) and a deadlock.
R=$(cd "$(dirname "$0")/.." && pwd)
B=$R/rux/build
V=$R/packages/verify
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
pass=0; fail=0
project() { # dir: a project with the package and an empty main.rux
  mkdir -p "$1/pkgs/verify"
  cp "$V/verify.rux" "$V/package.toml" "$1/pkgs/verify/"
  printf 'name = "model"\nversion = "0.1.0"\nlanguage = "rux"\nentry = "main.rux"\n\n[dependencies.verify]\npath = "pkgs/verify"\n\n[permissions.root]\ncaps = ["STDIO"]\n\n[permissions.verify]\ncaps = ["STDIO"]\n' > "$1/rux.toml"
}
run() { # name exit-code first-word: the program is in $W/p/main.rux
  if ! (cd "$W/p" && "$B/rulc" main.rux "$W/m") > /dev/null 2> "$W/err"; then
    echo "FAIL $1: not built: $(head -n 3 "$W/err")"; fail=$((fail+1)); return
  fi
  timeout 120 "$W/m" > "$W/out"; code=$?
  head=$(head -n 1 "$W/out")
  if [ "$code" = "$2" ] && [ "${head%% *}" = "$3" ]; then pass=$((pass+1)); else fail=$((fail+1)); echo "FAIL $1"; fi
  echo "  $1: $head (exit $code)"
  # a model that checks liveness says so after its first line
  if [ "$1" = cancel ]; then
    if grep -q '^LIVE PROVED' "$W/out"; then pass=$((pass+1)); else fail=$((fail+1)); echo "FAIL $1: liveness"; fi
  fi
}
# the real rt_wait (rux/rt/sys.S): two threads sleep in it and wake without a wake while a third one still works
if ! command -v gdb > /dev/null 2>&1 || [ "$(uname -m)" != x86_64 ]; then echo "  runtime, wake without a wake: SKIP (needs gdb on x86_64)"
elif ! (cd "$R/rux/tests/spurious" && "$B/rulc" slow_send.rux "$W/slow") > /dev/null 2> "$W/err"; then
  echo "FAIL runtime: not built: $(head -n 3 "$W/err")"; fail=$((fail+1))
else
  got=$(timeout 120 gdb -q -nx -batch -x "$R/rux/tests/spurious/wake.gdb" "$W/slow" 2> /dev/null | grep -E '^(woken|exit) ' | tr '\n' ' ')
  if [ "$got" = "woken 2 exit 42 " ]; then pass=$((pass+1)); else fail=$((fail+1)); echo "FAIL runtime"; fi
  echo "  runtime, wake without a wake: $got"
fi
project "$W/p"
for m in chan_futex cancel; do
  last=$(grep -c '^#   [0-9] ' "$V/models/$m.rux")
  i=0
  while [ $i -le "$last" ]; do
    sed "s/^const MUTANT = 0\$/const MUTANT = $i/" "$V/models/$m.rux" > "$W/p/main.rux"
    if [ $i = 0 ]; then run "$m" 0 PROVED; else run "$m mutant $i" 2 VIOLATED; fi
    i=$((i+1))
  done
done
# a counter that never ends: the limit of states gives BOUNDED, the model's own range UNKNOWN, no action a deadlock
count() { # limit-of-states body
  cat > "$W/p/main.rux" <<EOM
cap STDIO

use verify

entry fn main() -> i64 {
  verify::start(1, $1)
  verify::set(0, 0)
  verify::init()
  var rounds = 0
  while rounds < 1000 @bound(1000) {
    break if verify::take() == 0
    rounds += 1
    let x = verify::get(0)
    verify::begin()
    verify::set(0, x + 1)
    $2
    verify::close(0)
  }
  sys_exit(verify::report())
  return 0
}
EOM
}
count 100 'let n = verify::emit(0)'
run "limit of states" 1 BOUNDED
count 100 'if x > 5 {
      verify::unknown()
    }
    let n = verify::emit(0)'
run "out of range" 3 UNKNOWN
count 100 'if x < 5 {
      let n = verify::emit(0)
    }'
run "deadlock" 2 VIOLATED
# liveness (V2): a counter 0 -> 1 -> 2 by action 0, and a bit that action 1 flips for ever. From the start, the
# counter reaches 2 only when action 0 is fair.
live() { # fair-mask
  cat > "$W/p/main.rux" <<EOM
cap STDIO

use verify

entry fn main() -> i64 {
  verify::start(2, 100)
  verify::set(0, 0)
  verify::set(1, 0)
  verify::init()
  verify::fair($1)
  var rounds = 0
  while rounds < 100 @bound(100) {
    break if verify::take() == 0
    rounds += 1
    let x = verify::get(0)
    var bits = 0
    if x == 0 {
      bits = 1
    }
    if x == 2 {
      bits = 2
    }
    verify::label(bits)
    if x < 2 {
      verify::begin()
      verify::set(0, x + 1)
      let a = verify::emit(0)
    }
    verify::begin()
    verify::set(1, 1 - verify::get(1))
    let b = verify::emit(1)
    verify::close(0)
  }
  let r = verify::report()
  sys_exit(verify::live())
  return 0
}
EOM
  if ! (cd "$W/p" && "$B/rulc" main.rux "$W/m") > /dev/null 2> "$W/err"; then
    echo "FAIL live: not built: $(head -n 3 "$W/err")"; fail=$((fail+1)); return
  fi
  timeout 120 "$W/m" > "$W/out"; code=$?
  if [ "$code" = "$2" ] && grep -q "$3" "$W/out"; then pass=$((pass+1)); else fail=$((fail+1)); echo "FAIL live fair=$1"; fi
  echo "  liveness, fair $1: $(grep LIVE "$W/out") (exit $code)"
}
live 1 0 "LIVE PROVED"
live 0 2 "VIOLATED LIVE"
live 2 2 "VIOLATED LIVE"
echo "verify: pass=$pass fail=$fail"
[ $fail -eq 0 ]
