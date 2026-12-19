#!/bin/sh
# selfhost/golden/tools/regen_trace_autotune.sh: rebuild the trace and autotune goldens of
# selfhost/tools/check_tools.sh from the Rust oracle (`rul trace` and `rul autotune`).
# The corpus is the same as check_tools.sh: every .rl under selfhost/golden/asm and
# selfhost/tests/wp-tools. Each image runs in an empty directory (no data/ files, so the
# synthetic arena data of the oracle is the only input; check_tools.sh does the same).
#
# Layout: golden/tools/trace/<name>.{out,err,exit}; golden/tools/autotune/<name>.{out,err,exit}.
# Determinism: each image runs RUNS times. A trace whose runs differ is marked `<name>.unstable`
# (its node values depend on the clock, e.g. SysClockGettime): check_tools.sh then compares only
# the fields that every run agrees on (NODE OPCODE LIVE KIND LEN, and the header). An autotune
# run that succeeds is timing-dependent by nature: it gets `<name>.timed` and check_tools.sh does
# not compare its .out (the policy choice and the timings depend on the machine).
#
# Needs the Rust oracle: RUL=/path/to/rul (default: <repo root>/target/release/rul).
set -u
G=$(cd "$(dirname "$0")" && pwd)
S=$(cd "$G/../.." && pwd)
RUL=${RUL:-$S/../target/release/rul}
RUNS=${RUNS:-3}
[ -x "$RUL" ] || { echo "regen: no Rust oracle at $RUL (set RUL=)"; exit 2; }
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
mkdir -p "$W/run"
rm -rf "$G/trace" "$G/autotune"
mkdir -p "$G/trace" "$G/autotune"
corpus() {
  (cd "$S/golden/asm" && find . -name '*.rl' | sed 's|^\./||' | sort)
  (cd "$S/tests/wp-tools" && find . -name '*.rl' | sed 's|^\./|wp-tools/|' | sort)
}
image() {
  case $1 in
    wp-tools/*) echo "$S/tests/$1" ;;
    *) echo "$S/golden/asm/$1" ;;
  esac
}
fail=0
corpus | while read -r name; do
  img=$(image "$name")
  mkdir -p "$G/trace/$(dirname "$name")" "$G/autotune/$(dirname "$name")"
  # trace: RUNS runs, all must agree for a stable golden
  stable=1
  i=0
  while [ $i -lt "$RUNS" ]; do
    (cd "$W/run" && "$RUL" trace "$img" > "$W/t$i.out" 2> "$W/t$i.err" < /dev/null; echo $? > "$W/t$i.exit")
    if [ $i -gt 0 ]; then
      cmp -s "$W/t0.out" "$W/t$i.out" && cmp -s "$W/t0.exit" "$W/t$i.exit" && cmp -s "$W/t0.err" "$W/t$i.err" || stable=0
    fi
    i=$((i + 1))
  done
  cp "$W/t0.out" "$G/trace/$name.out"
  cp "$W/t0.err" "$G/trace/$name.err"
  cp "$W/t0.exit" "$G/trace/$name.exit"
  [ $stable = 1 ] || touch "$G/trace/$name.unstable"
  # autotune: one run is enough for an error (the message is deterministic); a success is timed
  (cd "$W/run" && "$RUL" autotune "$img" > "$W/a.out" 2> "$W/a.err" < /dev/null; echo $? > "$W/a.exit")
  cp "$W/a.err" "$G/autotune/$name.err"
  cp "$W/a.exit" "$G/autotune/$name.exit"
  if [ "$(cat "$W/a.exit")" = 0 ]; then
    # a success keeps no output: its timings differ from run to run. Its deterministic part is the
    # policy of each candidate, in search order
    : > "$G/autotune/$name.out"
    touch "$G/autotune/$name.timed"
    sed -n 's/^  - Policy=\([A-Za-z0-9]*\).*/\1/p' "$W/a.out" > "$G/autotune/$name.candidates"
  else
    cp "$W/a.out" "$G/autotune/$name.out"
  fi
done || fail=1
echo "trace: $(find "$G/trace" -name '*.out' | wc -l) goldens, $(find "$G/trace" -name '*.unstable' | wc -l) unstable; autotune: $(find "$G/autotune" -name '*.exit' | wc -l) goldens, $(find "$G/autotune" -name '*.timed' | wc -l) timed"
exit $fail
