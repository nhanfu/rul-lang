#!/usr/bin/env python3
"""Microbenchmarks of kernel fn (columnar Funcs over RegionColumn) against the same loops in C.

usage: kernel_bench.py WORK_DIR LABEL=BUILD_DIR... [--runs=N]

Each program calls one kernel 20000 times on 4096 elements (the arithmetic opcodes, the reductions and
SelectZero). The C loops are compiled with gcc -O2 and -O3, AVX2, no contraction. Prints the median run
time in milliseconds. col_time.c starts the programs.
"""
import os, subprocess, sys

kernels = {
 "add":   ("store_col(y, n, a + b)\n  return 0.0", "y[i] = x[i] + y[i];"),
 "arith": ("store_col(y, n, (a * 0.5 - b) / (a + 1.0))\n  return 0.0", "y[i] = (x[i] * 0.5 - y[i]) / (x[i] + 1.0);"),
 "sum":   ("return sum(a * b)", None), "max": ("return max_of(a)", None), "min": ("return min_of(a)", None),
 "select":("let m = col(src, n)\n  return sum(select(m, a))", None),
}
rux = '''cap STDIO

arena x: f64 slot 0 min 4096 max 4096
arena y: f64 slot 1 min 4096 max 4096
arena src: bool slot 2 min 4096 max 4096

kernel fn f(n: i64) -> f64 {
  let a = col(x, n)
  let b = col(y, n)
  %s
}

entry fn main() -> i64 {
  new(x, 4096)
  new(y, 4096)
  new(src, 4096)
  var i = 0
  while i < 4096 @bound(4096) {
    x[i] = f64(i)
    y[i] = 1.0
    src[i] = i %% 3 == 0
    i = i + 1
  }
  var r = 0
  var acc = 0.0
  while r < 20000 @bound(20000) {
    acc = acc + f(4096)
    r = r + 1
  }
  var bad = 0
  if acc + y[7] == 12345.0 {
    bad = 1
  }
  sys_exit(bad)
  return 0
}
'''
cref = {
 "add":"y[i] = x[i] + y[i];", "arith":"y[i] = (x[i] * 0.5 - y[i]) / (x[i] + 1.0);",
 "sum":"sum", "max":"max", "min":"min", "select":"select"}
c = r'''#include <immintrin.h>
static double x[4096], y[4096]; static unsigned char m[4096];
__attribute__((noinline)) static double f(long n) {
%s
}
int main() { for (int i = 0; i < 4096; i++) x[i] = i, y[i] = 1, m[i] = i %% 3 == 0; double acc = 0;
  for (int r = 0; r < 20000; r++) { acc += f(4096); asm volatile("" :: "r"(x), "r"(y), "r"(m) : "memory"); }
  return acc + y[7] == 12345.0; }
'''
def cbody(k):
    if k in ("add", "arith"):
        return "  for (long i = 0; i < n; i++) %s\n  return 0;" % cref[k]
    if k in ("sum", "select"):
        v = "_mm256_mul_pd(_mm256_loadu_pd(x+i+J), _mm256_loadu_pd(y+i+J))" if k == "sum" else \
            "_mm256_and_pd(_mm256_loadu_pd(x+i+J), _mm256_castsi256_pd(_mm256_sub_epi64(_mm256_setzero_si256(), _mm256_cvtepu8_epi64(_mm_loadu_si32(m+i+J)))))"
        return "  __m256d s0 = _mm256_setzero_pd(), s1 = s0;\n  for (long i = 0; i < n; i += 8) { s0 = _mm256_add_pd(s0, %s); s1 = _mm256_add_pd(s1, %s); }\n  double l[8]; _mm256_storeu_pd(l, s0); _mm256_storeu_pd(l+4, s1);\n  return (((l[0]+l[1])+(l[2]+l[3]))+(l[4]+l[5]))+(l[6]+l[7]);" % (v.replace("+J", ""), v.replace("+J", "+4"))
    op, init = ("max", "-__builtin_inf()") if k == "max" else ("min", "__builtin_inf()")
    cmp = ">" if k == "max" else "<"
    return "  __m256d s0 = _mm256_set1_pd(%s), s1 = s0;\n  for (long i = 0; i < n; i += 8) { s0 = _mm256_%s_pd(s0, _mm256_loadu_pd(x+i)); s1 = _mm256_%s_pd(s1, _mm256_loadu_pd(x+i+4)); }\n  double l[8]; _mm256_storeu_pd(l, s0); _mm256_storeu_pd(l+4, s1); double r = l[0];\n  for (int j = 1; j < 8; j++) r = r %s l[j] ? r : l[j];\n  return r;" % (init, op, op, cmp)


def build(tools, src, out):
    with open(src, "rb") as f:
        x = f.read()
    for t in ("rux", "asm", "vfy", "x64"):
        cmd = [os.path.join(tools, t)] + (["k.rux"] if t == "rux" else [])
        p = subprocess.run(cmd, input=x, capture_output=True)
        if p.returncode:
            raise SystemExit("%s failed on %s: %s" % (t, src, p.stderr.decode()[-400:]))
        x = p.stdout
    with open(out, "wb") as f:
        f.write(x)
    os.chmod(out, 0o755)


def main():
    runs = next((int(a[7:]) for a in sys.argv if a.startswith("--runs=")), 15)
    args = [a for a in sys.argv[1:] if not a.startswith("--runs=")]
    work = os.path.abspath(args[0])
    builds = [a.split("=", 1) for a in args[1:]]
    os.makedirs(work, exist_ok=True)
    here = os.path.dirname(os.path.abspath(__file__))
    timer = os.path.join(work, "col_time")
    subprocess.run(["gcc", "-O2", "-static", os.path.join(here, "col_time.c"), "-o", timer], check=True)
    print("%-8s %8s %8s" % ("kernel", "gcc-O2", "gcc-O3") + "".join(" %8s" % label for label, _ in builds))
    for k, (body, _) in kernels.items():
        src, csrc = os.path.join(work, k + ".rux"), os.path.join(work, k + ".c")
        open(src, "w").write(rux % body)
        open(csrc, "w").write(c % cbody(k))
        exes = []
        for o in ("2", "3"):
            exes.append(os.path.join(work, "%s.O%s" % (k, o)))
            subprocess.run(["gcc", "-O" + o, "-mavx2", "-ffp-contract=off", csrc, "-o", exes[-1]], check=True)
        for label, tools in builds:
            exes.append(os.path.join(work, "%s.%s" % (k, label)))
            build(tools, src, exes[-1])
        row = []
        for exe in exes:
            out = subprocess.run([timer, str(runs), exe], capture_output=True, check=True).stdout
            row.append(float(out.split()[0]) / 1000.0)
        print("%-8s " % k + " ".join("%8.1f" % v for v in row), flush=True)


if __name__ == "__main__":
    main()
