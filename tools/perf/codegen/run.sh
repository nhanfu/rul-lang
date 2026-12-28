#!/bin/bash
# tools/perf/codegen/run.sh [REPS] [OUT]: the benchmark set for the generated code, N3 step A5.
#
# Each case is one executable (or one run of the compiler), timed as a whole process: wall time from
# fork to exit, and peak memory, via tools/perf/measure.py. That includes loading the input file, so
# the C and Rul programs are timed the same way. The cases and their reference:
#   f64-column   tools/perf/c-vs-rul/main.rux (f64 select and sum, 64 MiB column)
#                reference: tools/perf/c-vs-rul/main.c, built twice: AVX2 intrinsics, and -O3 -ffast-math
#                auto-vectorized (c-intrinsics, c-autovec). Each runs one iteration per process.
#   hash-sha256  tools/perf/v0_5_exit/sha256.rux (SHA-256 of a 64 MiB message, read from stdin)
#                reference: none in the repository (the rul-bench set has no hash kernel)
#   sort-*       examples/sort/{insertion,selection,bubble,counting}.rux (8 values, one run is tiny)
#                reference: none in the repository
#   join-nested  examples/join/nested.rux
#                reference: none in the repository
#   compiler-asm rux/build/asm on rux/rux.rul, the .rul text of the Rux front end on rux/rux.rux (2.3 MB)
#                reference: none (the Rust asm is not in the repository); the input is made once, untimed
# Repetitions: REPS for the f64 kernels (default 30), 10 for sha256 and asm, 200 for the sort and join
# programs (they run in about a millisecond). Every case gets one untimed warm-up run first.
#
# Output: OUT/samples.tsv (raw samples: case, stage, rep, wall, rss_kib, exit), OUT/summary.tsv (median
# and p95 from those samples, tools/perf/stats.py summary) and OUT/checks.txt (the outputs compared once:
# Rul f64 result against the C result, Rul sha256 digest against sha256sum). Needs rux/build (bootstrap)
# and a C compiler (cc). Rerun: bash tools/perf/codegen/run.sh [REPS] [OUT]
set -u
R=$(cd "$(dirname "$0")/../../.." && pwd)
B=$R/rux/build
M=$R/tools/perf/measure.py
S=$R/tools/perf/stats.py
REPS=${1:-30}
OUT=${2:-$R/tools/perf/results/codegen-$(date +%Y%m%d-%H%M%S)}
for t in rux rulc asm; do
  [ -x "$B/$t" ] || { echo "codegen/run.sh: $B/$t is missing: run rux/bootstrap.sh first" >&2; exit 1; }
done
command -v cc > /dev/null || { echo "codegen/run.sh: no C compiler (cc)" >&2; exit 1; }
mkdir -p "$OUT/bin" "$OUT/data"
SAMPLES=$OUT/samples.tsv
CHECKS=$OUT/checks.txt
printf 'case\tstage\trep\twall\trss_kib\texit\n' > "$SAMPLES"
: > "$CHECKS"
BIN=$OUT/bin
DATA=$OUT/data
LIB=("--lib=$R/stdlib" "--lib=$R/rux" "--lib=$R")

# inputs: the 64 MiB f64 column (the same formula as tools/perf/c-vs-rul/gen_data.py, N = 8388608), a
# 64 MiB message for sha256 (bytes 0 to 255 repeated), and the 2.3 MB .rul text of rux/rux.rux
python3 -I - "$DATA/arena_0.bin" "$DATA/msg.bin" << 'PY'
import array, sys
N = 8388608
col = array.array("d", ((i * 2654435761 % 1000) * 0.5 for i in range(N)))
open(sys.argv[1], "wb").write(col.tobytes())
open(sys.argv[2], "wb").write(bytes(range(256)) * (67108864 // 256))
PY
"$B/rux" "$R/rux/rux.rux" "${LIB[@]}" < "$R/rux/rux.rux" > "$DATA/rux.rul" 2> "$OUT/rux.err" || { echo "codegen/run.sh: rux on rux/rux.rux failed" >&2; exit 1; }

# builds: a failing build is reported and its cases are skipped
build() { # NAME: a Rul program to $BIN/NAME, from the sources given after it
  local name=$1; shift
  if "$B/rulc" "$@" "$BIN/$name" > "$OUT/build.$name.log" 2>&1; then
    echo "build $name: ok" >> "$CHECKS"
  else
    echo "build $name: FAILED (see build.$name.log)" >> "$CHECKS"
    echo "codegen/run.sh: build $name failed" >&2
  fi
}
build f64 "$R/tools/perf/c-vs-rul/main.rux"
build sha256 --allow-unverified "$R/tools/perf/v0_5_exit/sha256.rux"
build sort-insertion "$R/examples/sort/insertion.rux"
build sort-selection "$R/examples/sort/selection.rux"
build sort-bubble "$R/examples/sort/bubble.rux"
build sort-counting "$R/examples/sort/counting.rux"
build join-nested "$R/examples/join/nested.rux"
cc -O3 -march=native -o "$BIN/c-intrinsics" "$R/tools/perf/c-vs-rul/main.c" && echo "build c-intrinsics: ok" >> "$CHECKS"
cc -O3 -march=native -DRUL_BENCH_NO_INTRINSICS -ffast-math -o "$BIN/c-autovec" "$R/tools/perf/c-vs-rul/main.c" && echo "build c-autovec: ok" >> "$CHECKS"

# checks, once, before timing: the same answer from both sides
if [ -x "$BIN/f64" ] && [ -x "$BIN/c-intrinsics" ]; then
  "$BIN/f64" "$DATA/arena_0.bin" > "$OUT/f64.out" 2> /dev/null
  "$BIN/c-intrinsics" "$DATA/arena_0.bin" 1 > "$OUT/c.out"
  python3 -I - "$OUT/f64.out" "$OUT/c.out" >> "$CHECKS" << 'PY'
import re, struct, sys
rul = struct.unpack("<d", open(sys.argv[1], "rb").read()[:8])[0]
c = float(re.search(r"result=(\S+)", open(sys.argv[2]).read()).group(1))
ok = abs(rul - c) <= 1e-9 * max(abs(c), 1.0)
print(f"f64 check: rul {rul:.10e}, c {c:.10e}: {'agree' if ok else 'DIFFER'}")
PY
fi
if [ -x "$BIN/sha256" ]; then
  "$BIN/sha256" < "$DATA/msg.bin" > "$OUT/sha.out" 2> /dev/null
  want=$(sha256sum "$DATA/msg.bin" | cut -c1-64)
  got=$(od -An -tx1 -v "$OUT/sha.out" | tr -d ' \n')
  if [ "$got" = "$want" ]; then echo "sha256 check: digest agrees with sha256sum" >> "$CHECKS"; else echo "sha256 check: DIFFERS from sha256sum (got $got, want $want)" >> "$CHECKS"; fi
fi

# one case: CASE STAGE REPS INPUT CMD [ARG...]: INPUT is the file given as stdin, or `-` for none
sample() {
  local case=$1 stage=$2 reps=$3 in=$4 line rep
  shift 4
  local err=$OUT/$case.$stage.err
  python3 -I "$M" "$in" - "$err" "$@" > /dev/null 2>&1
  for rep in $(seq 1 "$reps"); do
    line=$(python3 -I "$M" "$in" - "$err" "$@") || line=""
    [ -n "$line" ] || line=$'-\t-\t-'
    printf '%s\t%s\t%s\t%s\n' "$case" "$stage" "$rep" "$line" >> "$SAMPLES"
  done
}

[ -x "$BIN/f64" ] && sample f64-column rul-aot "$REPS" - "$BIN/f64" "$DATA/arena_0.bin"
[ -x "$BIN/c-intrinsics" ] && sample f64-column c-intrinsics "$REPS" - "$BIN/c-intrinsics" "$DATA/arena_0.bin" 1
[ -x "$BIN/c-autovec" ] && sample f64-column c-autovec "$REPS" - "$BIN/c-autovec" "$DATA/arena_0.bin" 1
[ -x "$BIN/sha256" ] && sample hash-sha256 rul-aot 10 "$DATA/msg.bin" "$BIN/sha256"
for p in insertion selection bubble counting; do
  [ -x "$BIN/sort-$p" ] && sample "sort-$p" rul-aot 200 - "$BIN/sort-$p"
done
[ -x "$BIN/join-nested" ] && sample join-nested rul-aot 200 - "$BIN/join-nested"
sample compiler-asm asm 10 "$DATA/rux.rul" "$B/asm"

python3 -I "$S" summary "$SAMPLES" > "$OUT/summary.tsv"
echo "codegen/run.sh: wrote $OUT" >&2
