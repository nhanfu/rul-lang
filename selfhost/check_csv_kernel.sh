#!/bin/bash
# selfhost/check_csv_kernel.sh: the csv_kernel module (AVX2 columnar kernels: SelectZero, ReduceSum,
# ReduceMin, ReduceMax) linked into csv_agg, built natively and compared with an independent reference.
#
# csv_agg (perf/v0_7_exit/csv_agg.rux, with stdlib/io.rux) imports csv::active_rev, csv::min_price and
# csv::max_price from the kernel module. The module is perf/v0_7_exit/csv_kernel.rux when it exists,
# else perf/v0_7_exit/csv_kernel.rul. The linked program goes through vfy and x64 to a native binary.
# Each generated CSV (empty, one row, a few rows, 9 and 16 rows for the 8-lane kernel, 100 rows, 5000
# rows, all flags 0, all flags 1) must print the line the reference computes in Python (exact integer
# cents: the kernel values are sums of products of integers far below 2^53). Exit 0 and empty stderr.
# Usage: selfhost/check_csv_kernel.sh
set -u
R=$(cd "$(dirname "$0")/.." && pwd)
B=$R/selfhost/build
V=$R/perf/v0_7_exit
if [ -f "$V/csv_kernel.rux" ]; then K=$V/csv_kernel.rux; else K=$V/csv_kernel.rul; fi
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1

fail() { echo "FAIL: $1"; exit 1; }

"$B/rux" csv_agg.rux < "$V/csv_agg.rux" > agg.rul 2> err.txt || fail "rux on csv_agg.rux: $(head -n 1 err.txt)"
"$B/rux" io.rux < "$R/stdlib/io.rux" > io.rul 2> err.txt || fail "rux on stdlib/io.rux: $(head -n 1 err.txt)"
case $K in
  *.rux) "$B/rux" csv_kernel.rux < "$K" > kernel.rul 2> err.txt || fail "rux on csv_kernel.rux: $(head -n 1 err.txt)" ;;
  *) cp "$K" kernel.rul ;;
esac
"$B/rul" link agg.rul io.rul kernel.rul -o linked.rl --entry csv_agg::main > link.txt 2>&1 \
  || fail "rul link: $(head -n 1 link.txt)"
"$B/vfy" < linked.rl > linked.vrl 2> err.txt || fail "vfy: $(head -n 1 err.txt)"
"$B/x64" < linked.vrl > csvagg 2> err.txt || fail "x64: $(head -n 1 err.txt)"
chmod +x csvagg

# name rows mode seed: mode mix (flags random), zero (all flags 0), one (all flags 1)
cases="empty:0:mix:1 one:1:mix:2 three:3:mix:3 nine:9:mix:4 sixteen:16:mix:5 hundred:100:mix:6 big:5000:mix:7 zeroflags:40:zero:8 oneflags:40:one:9"
same=0; diff=0
for c in $cases; do
  name=${c%%:*}; rest=${c#*:}; n=${rest%%:*}; rest=${rest#*:}; mode=${rest%%:*}; seed=${rest#*:}
  python3 -I - "$T/$name.csv" "$T/$name.want" "$n" "$mode" "$seed" <<'PY' || fail "reference generator for $name"
import random, sys
path, want, n, mode, seed = sys.argv[1], sys.argv[2], int(sys.argv[3]), sys.argv[4], int(sys.argv[5])
rnd = random.Random(seed)
rows = []
for i in range(n):
    if mode == "zero":
        flag = 0
    elif mode == "one":
        flag = 1
    else:
        flag = 1 if rnd.random() < 0.5 else 0
    cents = rnd.randint(0, 999999)
    qty = rnd.randint(0, 50)
    rows.append((i + 1, flag, cents, qty))
def fmt(c):
    return "%d.%02d" % (c // 100, c % 100)
with open(path, "w") as f:
    f.write("id,flag,price,qty\n")
    for (i, flag, cents, qty) in rows:
        f.write("%d,%d,%s,%d\n" % (i, flag, fmt(cents), qty))
if n == 0:
    line = "rows=0 active_rev=0.00 min_price=0.00 max_price=0.00"
else:
    active = sum(c * q for (_, flag, c, q) in rows if flag == 1)
    mn = min(c for (_, _, c, _) in rows)
    mx = max(c for (_, _, c, _) in rows)
    line = "rows=%d active_rev=%s min_price=%s max_price=%s" % (n, fmt(active), fmt(mn), fmt(mx))
with open(want, "w") as f:
    f.write(line + "\n")
PY
  timeout 20 ./csvagg "$T/$name.csv" > out.txt 2> err.txt; got=$?
  if [ "$got" = 0 ] && cmp -s out.txt "$T/$name.want" && [ ! -s err.txt ]; then
    same=$((same+1))
  else
    diff=$((diff+1)); echo "DIFF $name (exit $got): got $(head -c 200 out.txt) want $(cat "$T/$name.want")"
  fi
done
echo "csv_kernel: $same same, $diff different"
[ "$diff" -eq 0 ]
