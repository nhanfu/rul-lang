#!/bin/bash
# tools/perf/compile/run.sh [REPS] [OUT]: wall time and peak memory of each compiler tier, N3 step A1.
#
# Tiers, in the order of the pipeline that rux/ruxc runs for one program:
#   oblig   rux FILE --oblig                    the proof obligations of the program (generator)
#   kernel  rux/build/oblig                     the proof kernel on those obligations
#   rux     rux FILE [--proved] --mark-narrowing  the front end: Rux source to .rul text
#   asm     rux/build/asm                       .rul text to .rl image
#   vfy     rux/build/vfy                       verify the .rl image (writes the verified image)
#   opt     rux/build/opt                       single-pass optimizer of a verified image
#   x64     rux/build/x64                       .rl image to x86_64 ELF
# A program is `proved` when the obligations and the kernel are both accepted (exit 0); then rux runs
# with --proved, as rux/build/ruxc does. Otherwise it is `plain`. Each tier gets one untimed warm-up run,
# then REPS timed runs (default 5). Each tier reads the output of the tier before it, made once outside
# the timing. A tier whose input could not be made is not timed.
#
# Fixed set: 5 small programs (tools/perf/v0_5_exit), the examples (examples/sort and examples/join;
# examples/employee is left out: it is several modules, and ruxc checks those one unit at a time), and 5 compiler tools (rux/asm.rux, rux/vfy.rux, rux/x64.rux, rux/opt/opt.rux,
# rux/rux.rux). Run it from anywhere; it needs rux/build (rux/bootstrap.sh).
#
# Output: OUT/samples.tsv (one line per run: case, stage, rep, wall, rss_kib, exit), OUT/modes.tsv
# (case, mode, oblig exit, kernel exit), OUT/summary.tsv (tools/perf/stats.py summary). The exit code
# of each run is kept; a nonzero exit is data (for example the proof kernel refusing a program), not a
# failure of the script. The script exits 0 when it has finished the set.
set -u
R=$(cd "$(dirname "$0")/../../.." && pwd)
B=$R/rux/build
M=$R/tools/perf/measure.py
S=$R/tools/perf/stats.py
REPS=${1:-5}
OUT=${2:-$R/tools/perf/results/compile-$(date +%Y%m%d-%H%M%S)}
for t in rux oblig asm vfy opt x64; do
  [ -x "$B/$t" ] || { echo "run.sh: $B/$t is missing: run rux/bootstrap.sh first" >&2; exit 1; }
done
mkdir -p "$OUT"
SAMPLES=$OUT/samples.tsv
printf 'case\tstage\trep\twall\trss_kib\texit\n' > "$SAMPLES"
printf 'case\tmode\toblig_flag\toblig_exit\tkernel_exit\n' > "$OUT/modes.tsv"

# the fixed set: case name, then the source (relative to the repository)
CASES="
small/fib tools/perf/v0_5_exit/fib.rux
small/sha256 tools/perf/v0_5_exit/sha256.rux
small/brainfuck tools/perf/v0_5_exit/brainfuck.rux
small/sieve tools/perf/v0_5_exit/sieve.rux
small/quicksort tools/perf/v0_5_exit/quicksort.rux
examples/sort-insertion examples/sort/insertion.rux
examples/sort-selection examples/sort/selection.rux
examples/sort-bubble examples/sort/bubble.rux
examples/sort-counting examples/sort/counting.rux
examples/join-nested examples/join/nested.rux
tools/asm rux/asm.rux
tools/vfy rux/vfy.rux
tools/x64 rux/x64.rux
tools/opt rux/opt/opt.rux
tools/rux rux/rux.rux
"

STAGE_EXIT=0
# stage CASE STAGE IN OUT CMD [ARG...]: one untimed warm-up run, then REPS timed runs. IN and OUT are
# files or `-` (/dev/null). Sets STAGE_EXIT to the exit code of the last timed run.
stage() {
  local case=$1 stage=$2 in=$3 out=$4 rep line
  shift 4
  local err=$OUT/$(echo "$case" | tr / _).$stage.err
  python3 -I "$M" "$in" "$out" "$err" "$@" > /dev/null
  for rep in $(seq 1 "$REPS"); do
    line=$(python3 -I "$M" "$in" "$out" "$err" "$@") || line=""
    [ -n "$line" ] || line=$'-\t-\t-'
    printf '%s\t%s\t%s\t%s\n' "$case" "$stage" "$rep" "$line" >> "$SAMPLES"
    STAGE_EXIT=$(printf '%s' "$line" | cut -f3)
  done
}

while read -r case src; do
  [ -n "$case" ] || continue
  W=$OUT/$(echo "$case" | tr / _)
  mkdir -p "$W"
  P=$R/$src
  LIBS=("--lib=$R/stdlib" "--lib=$R/rux" "--lib=$R" "--lib=$(dirname "$P")")
  echo "run.sh: $case" >&2

  # the obligations, in the mode rux/build/ruxc picks: --oblig; when that fails, --oblig-jumps for a
  # `# proof_index` file and --oblig-data for the rest
  OBLF=--oblig
  if ! "$B/rux" "$P" --oblig "${LIBS[@]}" < "$P" > /dev/null 2>&1; then
    if [ "$(head -n 1 "$P")" = "# proof_index" ]; then OBLF=--oblig-jumps; else OBLF=--oblig-data; fi
  fi
  # the mode, as rux/build/ruxc decides it: proved when the obligations and the kernel are accepted
  stage "$case" oblig "$P" "$W/obl" "$B/rux" "$P" "$OBLF" "${LIBS[@]}"
  OBL=$STAGE_EXIT
  KER=skipped
  if [ "$OBL" = 0 ]; then
    stage "$case" kernel "$W/obl" - "$B/oblig"
    KER=$STAGE_EXIT
  fi
  if [ "$OBL" = 0 ] && [ "$KER" = 0 ]; then MODE=proved; FLAG=--proved; else MODE=plain; FLAG=; fi
  printf '%s\t%s\t%s\t%s\t%s\n' "$case" "$MODE" "$OBLF" "$OBL" "$KER" >> "$OUT/modes.tsv"

  # the front end, then the tiers after it; each needs the one before to have succeeded
  stage "$case" rux "$P" "$W/rul" "$B/rux" "$P" $FLAG --mark-narrowing "${LIBS[@]}"
  if [ "$STAGE_EXIT" = 0 ]; then
    stage "$case" asm "$W/rul" "$W/rl" "$B/asm"
    if [ "$STAGE_EXIT" = 0 ]; then
      stage "$case" vfy "$W/rl" "$W/vrl" "$B/vfy"
      if [ "$STAGE_EXIT" = 0 ]; then
        stage "$case" opt "$W/vrl" "$W/orl" "$B/opt"
        stage "$case" x64 "$W/vrl" "$W/elf" "$B/x64"
      fi
    fi
  fi
done <<< "$CASES"

python3 -I "$S" summary "$SAMPLES" > "$OUT/summary.tsv"
echo "run.sh: wrote $OUT" >&2
