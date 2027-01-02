#!/bin/sh
# rux/check_all.sh [--all] [--quick] [-j N]: the checks of a change in one command, side by side.
# Default: the bootstrap, rul test on rux/tests/rux (one file a job), the small gates and the proof gate.
# --all    every gate script of the tree in place of the small ones (some need cc, python3 or node)
# --quick  bootstrap --quick (for work in progress; run without it before a commit)
# -j N     jobs at a time (default: the number of processors)
# SKIP_BOOTSTRAP=1 uses rux/build as it is. GATE_TIMEOUT: seconds for one gate (default 900). Exit 0 when all passed.
R=$(cd "$(dirname "$0")/.." && pwd)
ALL=0; BQ=; J=$(nproc 2> /dev/null || echo 4)
while [ $# -gt 0 ]; do
  case $1 in
    --all) ALL=1 ;;
    --quick) BQ=--quick ;;
    -j) shift; J=$1 ;;
    *) echo "usage: rux/check_all.sh [--all] [--quick] [-j N]" >&2; exit 2 ;;
  esac
  shift
done
W=$(mktemp -d) || exit 2
trap 'rm -rf "$W"' EXIT
cd "$R" || exit 2
if [ "${SKIP_BOOTSTRAP:-0}" != 1 ]; then
  bash rux/bootstrap.sh $BQ > "$W/boot" 2>&1 || { tail -5 "$W/boot"; exit 1; }
  tail -n 1 "$W/boot"
fi
# one output file for each test file: the outputs of the jobs do not mix
(cd rux/tests/rux && ls -- *.rux | W=$W R=$R xargs -P "$J" -I{} sh -c '"$R/rux/build/rul" test ./{} > "$W/t.{}" 2>&1')
bad=0
cat "$W"/t.* | awk '/^[0-9]+ passed/ { p += $1; f += $3; s += $5 } END { print "rul test: " p " passed, " f " failed, " s " skipped" }'
for f in "$W"/t.*; do
  if ! grep -q '^[0-9]* passed, 0 failed' "$f"; then bad=1; echo "== ${f##*/t.}"; grep -A3 FAIL "$f" | head -12; fi
done
if [ $ALL = 1 ]; then
  gates=$(ls rux/check_*.sh rux/*/check_*.sh tools/bench/rul50/check_rul50.sh rux/tests/shared/run.sh rux/tests/crash/run.sh rux/tests/lines/run.sh 2> /dev/null | grep -v '^rux/check_all\.sh$')
else
  gates="rux/check_x64.sh rux/check_x64_checked.sh rux/check_traps.sh rux/check_asmsafe.sh rux/check_depth.sh rux/check_jumps.sh rux/check_modules.sh rux/check_lines.sh rux/check_proof.sh rux/check_nodemap.sh rux/check_prof.sh rux/tests/shared/run.sh"
fi
# these gates build rux/build/rul again, which other gates run: they go alone, after the rest
alone=; rest=
for g in $gates; do
  case $g in rux/check_cli.sh | rux/check_cli_rux.sh) alone="$alone $g" ;; *) rest="$rest $g" ;; esac
done
cat > "$W/gate.sh" <<'RUN'
n=$(echo "$1" | tr / _)
case $(head -n 1 "$1") in *bash*) sh=bash ;; *) sh=sh ;; esac
s=$(date +%s)
timeout "${GATE_TIMEOUT:-900}" $sh "$1" > "$W/g.$n" 2>&1
echo "$? $(($(date +%s) - s))" > "$W/r.$n"
RUN
export W
printf '%s\n' $rest | xargs -P "$J" -I{} sh "$W/gate.sh" {}
for g in $alone; do sh "$W/gate.sh" "$g"; done
for g in $gates; do
  n=$(echo "$g" | tr / _)
  read -r code secs < "$W/r.$n"
  state=ok; [ "$code" = 0 ] || state=FAIL; [ "$code" = 124 ] && state=TIMEOUT
  printf '%-8s %4ss  %s: %s\n' "$state" "$secs" "$g" "$(tail -n 1 "$W/g.$n" | cut -c1-90)"
  [ "$code" = 0 ] || { bad=1; grep -E 'FAIL|DIFF' "$W/g.$n" | head -3; }
done
exit $bad
