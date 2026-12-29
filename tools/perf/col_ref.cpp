// The C++ side of the columnar microbenchmarks: the same work as col_bench.py's .rul kernels.
// Usage: col_ref KERNEL DATA N. Writes the 8 result bytes on stdout.
#include <immintrin.h>
#define _MM_MALLOC_H_INCLUDED
extern "C" double log(double); extern "C" double exp(double);
// -DLIBM builds the ln and exp kernels; that binary links the C library and keeps its start-up
#include <sys/mman.h>

// no libc start: the binary does the same system calls as a .rul program
static long sys6(long n, long a, long b, long c, long d, long e, long f) {
    long r;
    register long r10 asm("r10") = d;
    register long r8 asm("r8") = e;
    register long r9 asm("r9") = f;
    asm volatile("syscall" : "=a"(r) : "a"(n), "D"(a), "S"(b), "d"(c), "r"(r10), "r"(r8), "r"(r9) : "rcx", "r11", "memory");
    return r;
}
__attribute__((noreturn)) static void quit(int c) { sys6(60, c, 0, 0, 0, 0, 0); __builtin_unreachable(); }
static bool same(const char *a, const char *b) { while (*a && *a == *b) a++, b++; return *a == *b; }

typedef __m256d V;
static inline V set1(double x) { return _mm256_set1_pd(x); }
static inline V ld(const double *p) { return _mm256_loadu_pd(p); }

// element k goes to lane k & 7
template <class F> static double sumv(long n, F f) {
    V s0 = _mm256_setzero_pd(), s1 = _mm256_setzero_pd();
    for (long i = 0; i + 8 <= n; i += 8) {
        s0 = _mm256_add_pd(s0, f(i));
        s1 = _mm256_add_pd(s1, f(i + 4));
    }
    double l[8];
    _mm256_storeu_pd(l, s0);
    _mm256_storeu_pd(l + 4, s1);
    return (((l[0] + l[1]) + (l[2] + l[3])) + (l[4] + l[5])) + (l[6] + l[7]);
}

template <class F> static double sums(long n, F f) {
    double l[8] = {0, 0, 0, 0, 0, 0, 0, 0};
    for (long i = 0; i + 8 <= n; i += 8)
        for (int j = 0; j < 8; j++)
            l[j] += f(i + j);
    return (((l[0] + l[1]) + (l[2] + l[3])) + (l[4] + l[5])) + (l[6] + l[7]);
}

extern "C" int run(long argc, char **argv) {
    if (argc < 4) return 64;
    long n = 0;
    for (const char *p = argv[3]; *p; p++) n = n * 10 + *p - '0';
    long fd = sys6(2, (long)argv[2], 0, 0, 0, 0, 0);
    if (fd < 0) return 66;
    long m = sys6(9, 0, n * 24, PROT_READ, MAP_PRIVATE, fd, 0);
    if (m < 0) return 66;
    const double *a = (const double *)m, *b = a + n, *ix = b + n;
    const char *k = argv[1];
    double r = 0;
#define IS(x) same(k, x)
    if (IS("sum") || IS("ring") || IS("assert")) {
        r = sumv(n, [&](long i) { return ld(a + i); });
        if (IS("assert") && !__builtin_isfinite(r)) return 70;
    } else if (IS("const")) {
        V c = set1(2.5);
        r = sumv(n, [&](long i) { return _mm256_add_pd(ld(a + i), c); });
    } else if (IS("slice")) {
        const double *s = a + 8;
        r = sumv(n - 8, [&](long i) { return ld(s + i); });
    } else if (IS("mutate") || IS("add")) {
        r = sumv(n, [&](long i) { return _mm256_add_pd(ld(a + i), ld(b + i)); });
    } else if (IS("sub")) {
        r = sumv(n, [&](long i) { return _mm256_sub_pd(ld(a + i), ld(b + i)); });
    } else if (IS("mul")) {
        r = sumv(n, [&](long i) { return _mm256_mul_pd(ld(a + i), ld(b + i)); });
    } else if (IS("div")) {
        r = sumv(n, [&](long i) { return _mm256_div_pd(ld(a + i), ld(b + i)); });
    } else if (IS("min")) {
        r = sumv(n, [&](long i) { return _mm256_min_pd(ld(a + i), ld(b + i)); });
    } else if (IS("max")) {
        r = sumv(n, [&](long i) { return _mm256_max_pd(ld(a + i), ld(b + i)); });
    } else if (IS("abs")) {
        V s = set1(-0.0);
        r = sumv(n, [&](long i) { return _mm256_andnot_pd(s, ld(a + i)); });
    } else if (IS("sqrt")) {
        r = sumv(n, [&](long i) { return _mm256_sqrt_pd(ld(a + i)); });
    } else if (IS("floor")) {
        r = sumv(n, [&](long i) { return _mm256_floor_pd(ld(a + i)); });
    } else if (IS("ceil")) {
        r = sumv(n, [&](long i) { return _mm256_ceil_pd(ld(a + i)); });
    } else if (IS("ln")) {
        #ifdef LIBM
        r = sums(n, [&](long i) { return __builtin_log(a[i]); });
#endif
    } else if (IS("exp")) {
        #ifdef LIBM
        r = sums(n, [&](long i) { return __builtin_exp(a[i]); });
#endif
    } else if (IS("fma")) {
        r = sumv(n, [&](long i) { return _mm256_fmadd_pd(ld(a + i), ld(b + i), ld(a + i)); });
    } else if (IS("cmpgt")) {
        r = sumv(n, [&](long i) { V x = ld(a + i); return _mm256_and_pd(_mm256_cmp_pd(x, ld(b + i), _CMP_GT_OS), x); });
    } else if (IS("cmplt")) {
        r = sumv(n, [&](long i) { V x = ld(a + i); return _mm256_and_pd(_mm256_cmp_pd(x, ld(b + i), _CMP_LT_OS), x); });
    } else if (IS("cmpeq")) {
        r = sumv(n, [&](long i) { V x = ld(a + i); return _mm256_and_pd(_mm256_cmp_pd(x, ld(b + i), _CMP_EQ_OQ), x); });
    } else if (IS("maskand") || IS("maskor")) {
        V c3 = set1(3.0), c7 = set1(7.0);
        if (IS("maskand"))
            r = sumv(n, [&](long i) { V x = ld(a + i); return _mm256_and_pd(_mm256_and_pd(_mm256_cmp_pd(x, c3, _CMP_GT_OS), _mm256_cmp_pd(ld(b + i), c7, _CMP_LT_OS)), x); });
        else
            r = sumv(n, [&](long i) { V x = ld(a + i); return _mm256_and_pd(_mm256_or_pd(_mm256_cmp_pd(x, c3, _CMP_GT_OS), _mm256_cmp_pd(ld(b + i), c7, _CMP_LT_OS)), x); });
    } else if (IS("select")) {
        V c = set1(5.0);
        r = sumv(n, [&](long i) { return _mm256_and_pd(_mm256_cmp_pd(ld(a + i), c, _CMP_GT_OS), ld(b + i)); });
    } else if (IS("filter")) {
        double l[8] = {0, 0, 0, 0, 0, 0, 0, 0};
        long c = 0;
        for (long i = 0; i < n; i++)
            if (a[i] > 5.0) l[c++ & 7] += b[i];
        r = (((l[0] + l[1]) + (l[2] + l[3])) + (l[4] + l[5])) + (l[6] + l[7]);
    } else if (IS("gather")) {
        r = sums(n, [&](long i) {
            double x = ix[i];
            long j = (long)x;
            if (!(x == (double)j) || (unsigned long)j >= (unsigned long)n) quit(71);
            return a[j];
        });
    } else if (IS("reducemax") || IS("reducemin")) {
        bool mx = IS("reducemax");
        V s = set1(mx ? -__builtin_inf() : __builtin_inf());
        for (long i = 0; i + 4 <= n; i += 4)
            s = mx ? _mm256_max_pd(ld(a + i), s) : _mm256_min_pd(ld(a + i), s);
        double l[4];
        _mm256_storeu_pd(l, s);
        r = l[0];
        for (int j = 1; j < 4; j++) r = mx ? (r > l[j] ? r : l[j]) : (r < l[j] ? r : l[j]);
    } else if (IS("chain")) {
        V c = set1(1.5), t = set1(5.0);
        r = sumv(n, [&](long i) {
            V x = ld(a + i), y = ld(b + i);
            V z = _mm256_sub_pd(_mm256_add_pd(_mm256_mul_pd(x, c), y), x);
            V v = _mm256_div_pd(_mm256_mul_pd(z, z), y);
            return _mm256_and_pd(_mm256_cmp_pd(x, t, _CMP_GT_OS), v);
        });
    } else {
        return 64;
    }
    return sys6(1, 1, (long)&r, 8, 0, 0, 0) == 8 ? 0 : 1;
}
#ifdef LIBM
int main(int argc, char **argv) { return run(argc, argv); }
#else
asm(".globl _start\n_start: mov (%rsp), %rdi\n lea 8(%rsp), %rsi\n and $-16, %rsp\n call run\n mov %eax, %edi\n mov $60, %eax\n syscall\n");
#endif
