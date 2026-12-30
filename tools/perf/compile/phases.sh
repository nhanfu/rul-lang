#!/bin/bash
# tools/perf/compile/phases.sh [REPS] [OUT]: per-phase time of the Rux front end on rux/rux.rux, N3 step A6.
#
# The front end (rux/build/rux) has no timing output of its own, and perf cannot sample here (see the
# note in doc/design/perf-baseline.md). The phase boundaries are the compiler's own stop flags:
#   tokens    rux rux.rux --tokens        stops after the lexer
#   ast       rux rux.rux --ast           stops after the parser
#   check     rux rux.rux --check         the whole front end, printing nothing
#   no-check  rux rux.rux --no-check      the whole front end without the check, printing the .rul
#   full      rux rux.rux                 the default: the whole front end, printing the .rul
# The phase times are differences of the medians: parse = ast - tokens, and so on. Each flag is run
# once untimed, then REPS times (default 5). Samples go to OUT/samples.tsv, medians to OUT/summary.tsv.
set -u
R=$(cd "$(dirname "$0")/../../.." && pwd)
B=$R/rux/build
M=$R/tools/perf/measure.py
S=$R/tools/perf/stats.py
REPS=${1:-5}
OUT=${2:-$R/tools/perf/results/phases-$(date +%Y%m%d-%H%M%S)}
[ -x "$B/rux" ] || { echo "phases.sh: $B/rux is missing: run rux/bootstrap.sh first" >&2; exit 1; }
mkdir -p "$OUT"
SAMPLES=$OUT/samples.tsv
printf 'case\tstage\trep\twall\trss_kib\texit\n' > "$SAMPLES"
SRC=$R/rux/rux.rux
LIB=("--lib=$R/stdlib" "--lib=$R/rux" "--lib=$R")
for pair in tokens:--tokens ast:--ast check:--check no-check:--no-check full:; do
  stage=${pair%%:*}
  flag=${pair#*:}
  args=("$B/rux" "$SRC")
  [ -z "$flag" ] || args+=("$flag")
  args+=("${LIB[@]}")
  python3 -I "$M" "$SRC" - "$OUT/$stage.err" "${args[@]}" > /dev/null 2>&1
  for rep in $(seq 1 "$REPS"); do
    line=$(python3 -I "$M" "$SRC" - "$OUT/$stage.err" "${args[@]}") || line=""
    [ -n "$line" ] || line=$'-\t-\t-'
    printf 'rux.rux\t%s\t%s\t%s\n' "$stage" "$rep" "$line" >> "$SAMPLES"
  done
done
python3 -I "$S" summary "$SAMPLES" > "$OUT/summary.tsv"
echo "phases.sh: wrote $OUT" >&2
