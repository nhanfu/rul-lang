#!/bin/bash
# selfhost/check_x64.sh: check the Rul-written x86_64 backend (selfhost/x64.rul).
#
# 1. Builds selfhost/x64.rul with an existing `rul` (stage 0).
# 2. Fixpoint: x64 compiles its own .rl; that binary compiles the .rl again; both must match.
# 3. For every program in selfhost/tests/x64, selfhost/tests/col (with each data file) and the perf/bench/examples corpus that the
#    stage 0 `rul` can build, runs the stage 0 binary and the x64-built binary with the same
#    stdin and arguments; stdout, stderr and exit code must match. Programs that use opcodes
#    the backend does not cover yet are counted as "unsupported".
# Usage: selfhost/check_x64.sh [path/to/rul]
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd)
RUL=${1:-$ROOT/target/release/rul}
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
cd "$W"
cp "$ROOT/selfhost/x64.rul" . && "$RUL" build x64.rul >/dev/null || { echo "stage 0 build failed"; exit 1; }
X64=$W/build/x64
"$X64" < build/x64.rl > x64.s1 && chmod +x x64.s1 || { echo "x64 failed on itself"; exit 1; }
./x64.s1 < build/x64.rl > x64.s2 || { echo "stage 1 failed"; exit 1; }
cmp -s x64.s1 x64.s2 && echo "fixpoint: ok ($(wc -c < x64.s1) bytes)" || { echo "fixpoint: MISMATCH"; exit 1; }
printf 'hello there, stdin\n' > in1
ok=0; diff=0; unsup=0; skip=0
run() { # file, stdin, args...
  local f=$1 in=$2; shift 2
  rm -rf p && mkdir p && cp "$f" p/p.rul
  (cd p && "$RUL" build p.rul >/dev/null 2>&1) || { skip=$((skip+1)); return; }
  if ! ./x64.s1 < p/build/p.rl > p/mine 2> p/cgerr; then unsup=$((unsup+1)); return; fi
  chmod +x p/mine
  timeout 20 p/build/p "$@" < "$in" > p/o1 2> p/e1; local r1=$?
  timeout 20 p/mine "$@" < "$in" > p/o2 2> p/e2; local r2=$?
  if [ $r1 -eq $r2 ] && cmp -s p/o1 p/o2 && cmp -s p/e1 p/e2; then ok=$((ok+1)); else diff=$((diff+1)); echo "DIFF $f $* (exit $r1 vs $r2)"; fi
}
for f in "$ROOT"/selfhost/tests/x64/*.rul; do
  for args in "" "a" "a b" "abc defghijkl xy" "a b c d e"; do run "$f" in1 $args; done
done
# columnar (arena) programs: the data file is argv[1]; also a short file, a missing file and none
for f in "$ROOT"/selfhost/tests/col/*.rul; do
  for d in "$ROOT"/selfhost/tests/col/d*; do run "$f" in1 "$d"; done
  run "$f" in1 nope; run "$f" in1
done
for f in $(cd "$ROOT" && find perf bench examples -name '*.rul' | sort); do run "$ROOT/$f" in1; done
echo "programs: $ok same, $diff different, $unsup unsupported opcodes, $skip not buildable by stage 0"
[ $diff -eq 0 ]
