#!/bin/sh
# selfhost/proof/bench_l2.sh [RUNS]: the L2 gate of selfhost/design/rux-proof.md (D-P8a): what the run-time contracts cost.
#
# The same `debit` program is built twice for each array size N: with its contracts (requires on entry, ensures
# before the return, invariants at the head of both loops) and without them. Each run makes N-slot debits: 16,000,000
# debit calls in total (OUTER = 16000000 / N outer rounds of N calls). Both builds must exit 0 and print the same
# Both must exit 0 (a failed contract would exit 63 and stop the run; a loop overrun would exit 70).
# Prints, for each N: the median wall time of RUNS runs (default 5) with and without contracts, and the overhead.
R=$(cd "$(dirname "$0")/../.." && pwd)
B=$R/selfhost/build
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
RUNS=${1:-5}

gen() { # gen N with|without > file.rux
  n=$1; mode=$2
  outer=$((16000000 / n))
  if [ "$mode" = with ]; then
    rq1="  requires 0 <= i && i < $n"; rq2="  requires 0 <= amt && amt < 1000"; en="  ensures result >= 0"
    iv1=" invariant 0 <= r && r <= $n"; iv2=" invariant 0 <= o && o <= $outer"; iv3=" invariant 0 <= j && j <= $n"
  else
    rq1=""; rq2=""; en=""; iv1=""; iv2=""; iv3=""
  fi
  cat <<SRC
cap STDIO

region acct: [i64; $n] slot 0

fn debit(i: i64, amt: i64) -> i64
$rq1
$rq2
$en
{
  var b = acct[i]
  if amt > b {
    return b
  }
  acct[i] = b - amt
  return b - amt
}

entry fn main() -> i64 {
  var r = 0
  while r < $n @bound($n)$iv1 {
    acct[r] = 1000000000
    r += 1
  }
  var o = 0
  while o < $outer @bound($outer)$iv2 {
    var j = 0
    while j < $n @bound($n)$iv3 {
      var x = debit(j, 3)
      j += 1
    }
    o += 1
  }
  sys_exit(0)
  return 0
}
SRC
}

now_ns() { date +%s%N; }

for n in 16 4096; do
  for mode in with without; do
    f=$W/debit_${n}_$mode
    gen $n $mode > $f.rux
    (cd $W && "$B/rux" debit_${n}_$mode.rux < debit_${n}_$mode.rux > debit_${n}_$mode.rul) || { echo "rux failed: $mode N=$n"; exit 1; }
    (cd $W && "$B/rulc" debit_${n}_$mode.rul debit_${n}_$mode.exe) > /dev/null 2>&1 || { echo "rulc failed: $mode N=$n"; exit 1; }
    times=""
    i=0
    while [ $i -lt $RUNS ]; do
      t0=$(now_ns)
      "$f.exe" > /dev/null 2>&1; rc=$?
      t1=$(now_ns)
      [ $rc -eq 0 ] || { echo "run failed: $mode N=$n exit $rc"; exit 1; }
      times="$times $(( (t1 - t0) / 1000000 ))"
      i=$((i + 1))
    done
    med=$(echo $times | tr ' ' '\n' | sort -n | sed -n "$(( (RUNS + 1) / 2 ))p")
    eval "med_${mode}_$n=$med"
    echo "N=$n $mode contracts: median ${med} ms over $RUNS runs (all:$times)"
  done
  eval "w=\$med_with_$n; o=\$med_without_$n"
  echo "N=$n overhead: $(( (w - o) * 100 / o ))% ($w ms against $o ms)"
done
