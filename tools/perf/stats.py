#!/usr/bin/env python3
"""Summaries of raw timing samples, and the run-to-run gate.

Samples are TSV with a header line `case<TAB>stage<TAB>rep<TAB>wall<TAB>rss_kib<TAB>exit`, written by
tools/perf/compile/run.sh and tools/perf/codegen/run.sh (one line per run of one command).

  python3 -I tools/perf/stats.py summary SAMPLES.tsv
      one line per (case, stage): n, median, p95, min, max wall seconds, peak RSS kiB, nonzero exits.
      p95 is the nearest-rank value: sorted[ceil(0.95 * n) - 1]. Median is the middle sample (mean of
      the two middle ones for an even n). The summary keeps the same columns, one line per pair.

  python3 -I tools/perf/stats.py table SUMMARY.tsv [peak]
      a markdown table, one row per case and one column per stage (in order of first appearance), with
      the median in milliseconds; `peak` gives the peak RSS in MiB instead.

  python3 -I tools/perf/stats.py compare A.summary.tsv B.summary.tsv [--tol 0.05]
      the run-to-run gate: for each (case, stage) in both files, the relative difference of the two
      medians, |a - b| / max(a, b). Prints the worst pairs and exits 1 if any pair is above --tol.
"""
import math
import sys
from collections import OrderedDict


def read_samples(path):
    groups = OrderedDict()
    with open(path, encoding="utf-8") as f:
        header = f.readline().rstrip("\n").split("\t")
        if header[:6] != ["case", "stage", "rep", "wall", "rss_kib", "exit"]:
            sys.exit(f"{path}: unexpected header {header}")
        for line in f:
            c, s, _rep, wall, rss, code = line.rstrip("\n").split("\t")
            groups.setdefault((c, s), []).append((float(wall), int(rss), int(code)))
    return groups


def median(xs):
    xs = sorted(xs)
    n = len(xs)
    return xs[n // 2] if n % 2 else (xs[n // 2 - 1] + xs[n // 2]) / 2


def p95(xs):
    xs = sorted(xs)
    return xs[math.ceil(0.95 * len(xs)) - 1]


def summary(path):
    print("case\tstage\tn\tmedian_s\tp95_s\tmin_s\tmax_s\tpeak_rss_kib\tnonzero_exit")
    for (c, s), rows in read_samples(path).items():
        walls = [r[0] for r in rows]
        rss = max(r[1] for r in rows)
        bad = sum(1 for r in rows if r[2] != 0)
        print(f"{c}\t{s}\t{len(rows)}\t{median(walls):.6f}\t{p95(walls):.6f}\t"
              f"{min(walls):.6f}\t{max(walls):.6f}\t{rss}\t{bad}")


def read_summary(path):
    out = OrderedDict()
    with open(path, encoding="utf-8") as f:
        header = f.readline().rstrip("\n").split("\t")
        for line in f:
            cols = dict(zip(header, line.rstrip("\n").split("\t")))
            out[(cols["case"], cols["stage"])] = float(cols["median_s"])
    return out


def compare(a_path, b_path, tol):
    a = read_summary(a_path)
    b = read_summary(b_path)
    rows = []
    for key in a:
        if key not in b:
            continue
        ma, mb = a[key], b[key]
        top = max(ma, mb)
        rel = 0.0 if top == 0 else abs(ma - mb) / top
        rows.append((rel, key, ma, mb))
    rows.sort(reverse=True)
    over = [r for r in rows if r[0] > tol]
    print(f"pairs compared: {len(rows)}; within {tol:.0%}: {len(rows) - len(over)}; above: {len(over)}")
    print("worst pairs (relative difference of the medians):")
    for rel, (c, s), ma, mb in rows[:10]:
        print(f"  {rel:7.2%}  {c} / {s}: {ma:.6f} s vs {mb:.6f} s")
    ta = sum(a[k] for k in a if k in b)
    tb = sum(b[k] for k in a if k in b)
    top = max(ta, tb)
    print(f"sum of medians: {ta:.6f} s vs {tb:.6f} s, relative difference {0 if top == 0 else abs(ta - tb) / top:.2%}")
    return 1 if over else 0


def table(path, what):
    cells = OrderedDict()
    stages = []
    cases = []
    with open(path, encoding="utf-8") as f:
        header = f.readline().rstrip("\n").split("\t")
        for line in f:
            cols = dict(zip(header, line.rstrip("\n").split("\t")))
            c, s = cols["case"], cols["stage"]
            if c not in cases:
                cases.append(c)
            if s not in stages:
                stages.append(s)
            if what == "peak":
                cells[(c, s)] = f"{int(cols['peak_rss_kib']) / 1024:.1f}"
            else:
                cells[(c, s)] = f"{float(cols['median_s']) * 1e3:.2f}"
    print("| case | " + " | ".join(stages) + " |")
    print("|---|" + "---|" * len(stages))
    for c in cases:
        print(f"| {c} | " + " | ".join(cells.get((c, s), "-") for s in stages) + " |")


def main(argv):
    if len(argv) >= 2 and argv[0] == "table":
        table(argv[1], argv[2] if len(argv) > 2 else "median")
        return 0
    if len(argv) >= 2 and argv[0] == "summary" and len(argv) == 2:
        summary(argv[1])
        return 0
    if len(argv) >= 3 and argv[0] == "compare":
        tol = 0.05
        if "--tol" in argv:
            tol = float(argv[argv.index("--tol") + 1])
        return compare(argv[1], argv[2], tol)
    sys.exit(__doc__)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
