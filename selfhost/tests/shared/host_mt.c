#define _GNU_SOURCE
#include <dlfcn.h>
#include <math.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include "cap_none_mt.h"

/* Host threads get 1 MiB stacks: glibc keeps the stacks of finished threads for reuse, and at the
   default 8 MiB (ulimit -s 8192) they would be counted as the library's 8 MiB context stacks. */
static pthread_attr_t *host_attr(void) {
    static pthread_attr_t a;
    static int done = 0;
    if (!done) { pthread_attr_init(&a); pthread_attr_setstacksize(&a, 1 << 20); done = 1; }
    return &a;
}

/* sin(1.0) of the C library, the bits the library export must return (the Rust test took them from Tier 0) */
static uint64_t sin_bits_1(void) { volatile double x = 1.0; double v = sin(x); uint64_t b; memcpy(&b, &v, sizeof(b)); return b; }

#define CHECK(cond, msg) do { \
    if (!(cond)) { \
        fprintf(stderr, "MT_POOL FAIL: %s (line %d)\n", (msg), __LINE__); \
        return 1; \
    } \
} while (0)

static double now_sec(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (double)ts.tv_sec + (double)ts.tv_nsec * 1e-9;
}

static int count_8m_stacks(void) {
    FILE *f = fopen("/proc/self/maps", "r");
    if (!f) return -1;
    int stacks = 0;
    char line[512];
    while (fgets(line, sizeof(line), f)) {
        unsigned long long lo = 0, hi = 0;
        char perms[8] = {0};
        unsigned long long off = 0;
        unsigned dev_maj = 0, dev_min = 0;
        unsigned long long inode = 0;
        if (sscanf(line, "%llx-%llx %7s %llx %x:%x %llu",
                   &lo, &hi, perms, &off, &dev_maj, &dev_min, &inode) == 7 &&
            inode == 0 && strchr(line, '/') == NULL && strchr(line, '[') == NULL &&
            (hi - lo) == 8388608ULL && perms[0] == 'r' && perms[1] == 'w') {
            stacks++;
        }
    }
    fclose(f);
    return stacks;
}

static int count_total_maps(void) {
    FILE *f = fopen("/proc/self/maps", "r");
    if (!f) return -1;
    int lines = 0;
    char buf[512];
    while (fgets(buf, sizeof(buf), f)) lines++;
    fclose(f);
    return lines;
}

typedef rul_abi_result_t (*fn_scale_t)(const rul_slice_t *, rul_slice_mut_t *, int64_t);
typedef rul_abi_result_t (*fn_sin_t)(double);
typedef rul_abi_result_t (*fn_add_t)(int64_t, int64_t);
typedef rul_abi_result_t (*fn_vec_t)(const rul_slice_t *, int64_t);
typedef rul_abi_result_t (*fn_t70_t)(double);
typedef rul_abi_result_t (*fn_t71_t)(const rul_slice_t *, int64_t);
typedef rul_abi_result_t (*fn_t72_t)(int64_t, int64_t);
typedef rul_abi_result_t (*fn_t73_t)(double);
typedef rul_abi_result_t (*fn_t74_t)(rul_slice_mut_t *);
typedef rul_abi_result_t (*fn_t75_t)(int64_t);
typedef rul_abi_result_t (*fn_hold_t)(rul_slice_mut_t *, int64_t, int64_t);

typedef struct {
    int tid;
    int iters;
    int kind; /* 0 = cap_none scale, 1 = rich ffi sin, 2 = mixed exports + traps */
    fn_scale_t f_scale;
    fn_sin_t f_sin;
    fn_add_t f_add;
    fn_vec_t f_vec;
    fn_t70_t f_t70;
    fn_t71_t f_t71;
    fn_t72_t f_t72;
    fn_t73_t f_t73;
    fn_t74_t f_t74;
    fn_t75_t f_t75;
    pthread_barrier_t *bar;
    int err;
} bench_arg_t;

static void *bench_worker(void *p) {
    bench_arg_t *a = (bench_arg_t *)p;
    int64_t src[4] = {3, 5, 7, 11};
    int64_t dst[4] = {0, 0, 0, 0};
    rul_slice_t ro = { src, sizeof(src) };
    rul_slice_mut_t mut = { dst, sizeof(dst) };
    /* Warm up this thread's pool slot before synchronizing start barrier. */
    if (a->kind == 0) {
        for (int w = 0; w < 16; w++) {
            rul_abi_result_t r = a->f_scale(&ro, &mut, 10);
            if (r.status != RUL_ABI_OK || r.bits != 260ULL) { a->err = 1; return NULL; }
        }
    } else if (a->kind == 1) {
        for (int w = 0; w < 16; w++) {
            rul_abi_result_t r = a->f_sin(1.0);
            if (r.status != RUL_ABI_OK || r.bits != sin_bits_1()) { a->err = 2; return NULL; }
        }
    }
    if (a->bar) pthread_barrier_wait(a->bar);

    if (a->kind == 0) {
        for (int i = 0; i < a->iters; i++) {
            rul_abi_result_t r = a->f_scale(&ro, &mut, 10);
            if (r.status != RUL_ABI_OK || r.reserved != 0 || r.bits != 260ULL || dst[3] != 110) {
                a->err = 10;
                return NULL;
            }
        }
    } else if (a->kind == 1) {
        for (int i = 0; i < a->iters; i++) {
            rul_abi_result_t r = a->f_sin(1.0);
            if (r.status != RUL_ABI_OK || r.reserved != 0 || r.bits != sin_bits_1()) {
                a->err = 11;
                return NULL;
            }
        }
    } else {
        /* Interleave pinned buffers, unpinned stdlib/vec, pinned_mask==0 scalar, and traps 70..=75. */
        for (int i = 0; i < a->iters; i++) {
            rul_abi_result_t r = a->f_scale(&ro, &mut, 2);
            if (r.status != RUL_ABI_OK || r.reserved != 0 || r.bits != 52ULL || dst[0] != 6) { a->err = 20; return NULL; }
            r = a->f_add(a->tid, i);
            if (r.status != RUL_ABI_OK || r.reserved != 0 || r.bits != (uint64_t)(a->tid + i)) { a->err = 21; return NULL; }
            r = a->f_vec(&ro, 1);
            if (r.status != RUL_ABI_OK || r.reserved != 0 || r.bits != 30ULL) { a->err = 22; return NULL; }
            switch (i % 6) {
                case 0:
                    r = a->f_t70(NAN);
                    if (r.status != RUL_TRAP_CONTRACT_FAILED || r.reserved != 0 || r.bits != 0ULL) { a->err = 30; return NULL; }
                    break;
                case 1:
                    r = a->f_t71(&ro, 99);
                    if (r.status != RUL_TRAP_BOUNDS_OOB || r.reserved != 0 || r.bits != 0ULL) { a->err = 31; return NULL; }
                    break;
                case 2:
                    r = a->f_t72(10, 0);
                    if (r.status != RUL_TRAP_INT_DIV_ERR || r.reserved != 0 || r.bits != 0ULL) { a->err = 32; return NULL; }
                    break;
                case 3:
                    r = a->f_t73(NAN);
                    if (r.status != RUL_TRAP_CAST_ERR || r.reserved != 0 || r.bits != 0ULL) { a->err = 33; return NULL; }
                    break;
                case 4:
                    r = a->f_t74(&mut);
                    if (r.status != RUL_TRAP_REGION_OOM || r.reserved != 0 || r.bits != 0ULL) { a->err = 34; return NULL; }
                    break;
                default:
                    r = a->f_t75(4500);
                    if (r.status != RUL_TRAP_STACK_OVERFLOW || r.reserved != 0 || r.bits != 0ULL) { a->err = 35; return NULL; }
                    break;
            }
        }
    }
    return NULL;
}

typedef struct {
    int tid;
    fn_hold_t f_hold;
    pthread_barrier_t *bar;
    int err;
} overflow_arg_t;

static void *overflow_worker(void *p) {
    overflow_arg_t *a = (overflow_arg_t *)p;
    int64_t slot_buf[2] = {0, 0};
    rul_slice_mut_t mut = { slot_buf, sizeof(slot_buf) };
    pthread_barrier_wait(a->bar);
    /* Hold active context for 40 ms so all 72 threads are simultaneously active (> 64 pool slots!). */
    rul_abi_result_t r = a->f_hold(&mut, 40000, a->tid + 10);
    int64_t expected = (a->tid + 10) * 3 + 7;
    if (r.status != RUL_ABI_OK || r.reserved != 0 || r.bits != (uint64_t)expected || slot_buf[0] != expected) {
        a->err = 1;
    }
    return NULL;
}

int main(int argc, char **argv) {
    CHECK(argc == 4, "expected cap_none.so, rich.so, overflow.so");
    long ncpus = sysconf(_SC_NPROCESSORS_ONLN);

    /* 1. CAP_NONE 1-thread vs 16-thread throughput scaling + steady-state zero VMA churn */
    void *h_none = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
    CHECK(h_none != NULL, "dlopen cap_none");
    fn_scale_t f_none_scale = (fn_scale_t)dlsym(h_none, "rul_cap_none_scale_sum");
    CHECK(f_none_scale != NULL, "dlsym rul_cap_none_scale_sum");

    /* Warm up 1 thread, verify zero VMA churn across 10,000 calls */
    {
        int64_t src[4] = {3, 5, 7, 11};
        int64_t dst[4] = {0};
        rul_slice_t ro = { src, sizeof(src) };
        rul_slice_mut_t mut = { dst, sizeof(dst) };
        CHECK(f_none_scale(&ro, &mut, 10).status == RUL_ABI_OK, "warmup steady state");
        int maps_before = count_total_maps();
        for (int i = 0; i < 10000; i++) {
            rul_abi_result_t r = f_none_scale(&ro, &mut, 10);
            CHECK(r.status == RUL_ABI_OK && r.bits == 260ULL, "steady state call");
        }
        int maps_after = count_total_maps();
        CHECK(maps_after == maps_before, "steady-state pool hits must cause ZERO VMA churn");
    }

    const int iters_1t = 120000;
    const int iters_16t = 40000;
    bench_arg_t a1;
    memset(&a1, 0, sizeof(a1));
    a1.iters = iters_1t;
    a1.kind = 0;
    a1.f_scale = f_none_scale;
    double t0 = now_sec();
    bench_worker(&a1);
    double dt_none_1 = now_sec() - t0;
    CHECK(a1.err == 0, "cap_none 1t ok");
    double tput_none_1 = (double)iters_1t / dt_none_1;

    pthread_t th[16];
    bench_arg_t args[16];
    pthread_barrier_t bar16;
    CHECK(pthread_barrier_init(&bar16, NULL, 16) == 0, "bar16 init");
    for (int t = 0; t < 16; t++) {
        memset(&args[t], 0, sizeof(args[t]));
        args[t].tid = t;
        args[t].iters = iters_16t;
        args[t].kind = 0;
        args[t].f_scale = f_none_scale;
        args[t].bar = &bar16;
        CHECK(pthread_create(&th[t], host_attr(), bench_worker, &args[t]) == 0, "create cap_none 16t");
    }
    t0 = now_sec();
    for (int t = 0; t < 16; t++) {
        CHECK(pthread_join(th[t], NULL) == 0, "join cap_none 16t");
        CHECK(args[t].err == 0, "cap_none 16t worker ok");
    }
    double dt_none_16 = now_sec() - t0;
    pthread_barrier_destroy(&bar16);
    double tput_none_16 = (double)(16 * iters_16t) / dt_none_16;
    CHECK(dlclose(h_none) == 0, "dlclose cap_none");

    /* 2. CAP_FFI | CAP_DIVERGE 1-thread vs 16-thread scaling + multi-export/trap isolation */
    void *h_rich = dlopen(argv[2], RTLD_NOW | RTLD_LOCAL);
    CHECK(h_rich != NULL, "dlopen rich");
    fn_sin_t f_sin = (fn_sin_t)dlsym(h_rich, "rul_ffi_sin");
    fn_scale_t f_rscale = (fn_scale_t)dlsym(h_rich, "rul_scale_copy_i64");
    fn_add_t f_radd = (fn_add_t)dlsym(h_rich, "rul_add_i64");
    fn_vec_t f_rvec = (fn_vec_t)dlsym(h_rich, "rul_vec_roundtrip");
    fn_t70_t f_t70 = (fn_t70_t)dlsym(h_rich, "rul_trap_assert70");
    fn_t71_t f_t71 = (fn_t71_t)dlsym(h_rich, "rul_trap_oob71");
    fn_t72_t f_t72 = (fn_t72_t)dlsym(h_rich, "rul_trap_div72");
    fn_t73_t f_t73 = (fn_t73_t)dlsym(h_rich, "rul_trap_cast73");
    fn_t74_t f_t74 = (fn_t74_t)dlsym(h_rich, "rul_trap_grow74");
    fn_t75_t f_t75 = (fn_t75_t)dlsym(h_rich, "rul_trap_recurse75");
    CHECK(f_sin && f_rscale && f_radd && f_rvec && f_t70 && f_t71 && f_t72 && f_t73 && f_t74 && f_t75,
          "dlsym rich exports");

    memset(&a1, 0, sizeof(a1));
    a1.iters = iters_1t;
    a1.kind = 1;
    a1.f_sin = f_sin;
    t0 = now_sec();
    bench_worker(&a1);
    double dt_ffi_1 = now_sec() - t0;
    CHECK(a1.err == 0, "rich ffi 1t ok");
    double tput_ffi_1 = (double)iters_1t / dt_ffi_1;

    CHECK(pthread_barrier_init(&bar16, NULL, 16) == 0, "bar16 ffi init");
    for (int t = 0; t < 16; t++) {
        memset(&args[t], 0, sizeof(args[t]));
        args[t].tid = t;
        args[t].iters = iters_16t;
        args[t].kind = 1;
        args[t].f_sin = f_sin;
        args[t].bar = &bar16;
        CHECK(pthread_create(&th[t], host_attr(), bench_worker, &args[t]) == 0, "create ffi 16t");
    }
    t0 = now_sec();
    for (int t = 0; t < 16; t++) {
        CHECK(pthread_join(th[t], NULL) == 0, "join ffi 16t");
        CHECK(args[t].err == 0, "ffi 16t worker ok");
    }
    double dt_ffi_16 = now_sec() - t0;
    pthread_barrier_destroy(&bar16);
    double tput_ffi_16 = (double)(16 * iters_16t) / dt_ffi_16;

    /* 2b. 16-thread mixed multi-export + traps 70..=75 zero-bleed stress */
    CHECK(pthread_barrier_init(&bar16, NULL, 16) == 0, "bar16 mixed init");
    for (int t = 0; t < 16; t++) {
        memset(&args[t], 0, sizeof(args[t]));
        args[t].tid = t;
        args[t].iters = 120;
        args[t].kind = 2;
        args[t].f_scale = f_rscale;
        args[t].f_add = f_radd;
        args[t].f_vec = f_rvec;
        args[t].f_t70 = f_t70;
        args[t].f_t71 = f_t71;
        args[t].f_t72 = f_t72;
        args[t].f_t73 = f_t73;
        args[t].f_t74 = f_t74;
        args[t].f_t75 = f_t75;
        args[t].bar = &bar16;
        CHECK(pthread_create(&th[t], host_attr(), bench_worker, &args[t]) == 0, "create mixed 16t");
    }
    for (int t = 0; t < 16; t++) {
        CHECK(pthread_join(th[t], NULL) == 0, "join mixed 16t");
        CHECK(args[t].err == 0, "mixed 16t worker ok");
    }
    pthread_barrier_destroy(&bar16);
    CHECK(dlclose(h_rich) == 0, "dlclose rich");

    /* 3. Barrier-synchronized 72-thread simultaneous active-call overflow (> 64 pool slots!) */
    int stacks_before_ov = count_8m_stacks();
    void *h_ov = dlopen(argv[3], RTLD_NOW | RTLD_LOCAL);
    CHECK(h_ov != NULL, "dlopen overflow");
    fn_hold_t f_hold = (fn_hold_t)dlsym(h_ov, "rul_hold_and_write");
    CHECK(f_hold != NULL, "dlsym rul_hold_and_write");

    pthread_t ov_th[72];
    overflow_arg_t ov_args[72];
    pthread_barrier_t bar72;
    CHECK(pthread_barrier_init(&bar72, NULL, 72) == 0, "bar72 init");
    for (int t = 0; t < 72; t++) {
        ov_args[t].tid = t;
        ov_args[t].f_hold = f_hold;
        ov_args[t].bar = &bar72;
        ov_args[t].err = 0;
        CHECK(pthread_create(&ov_th[t], host_attr(), overflow_worker, &ov_args[t]) == 0, "create overflow thread");
    }
    for (int t = 0; t < 72; t++) {
        CHECK(pthread_join(ov_th[t], NULL) == 0, "join overflow thread");
        CHECK(ov_args[t].err == 0, "overflow worker result ok");
    }
    pthread_barrier_destroy(&bar72);
    int stacks_after_72 = count_8m_stacks();
    CHECK(stacks_after_72 - stacks_before_ov <= 64,
          "overflow calls beyond 64 slots must fall back to munmap (at most 64 pooled stacks retained)");
    CHECK(stacks_after_72 - stacks_before_ov >= 1,
          "pool must retain cached stacks after 72-thread wave");
    CHECK(dlclose(h_ov) == 0, "dlclose overflow");
    int stacks_after_close = count_8m_stacks();
    CHECK(stacks_after_close == stacks_before_ov,
          "dlclose after 72-thread overflow must reclaim 100% of pooled stacks");

    printf("SCALING_OK ncpus=%ld cap_none_1t=%.0f/s cap_none_16t=%.0f/s (%.2fx) ffi_1t=%.0f/s ffi_16t=%.0f/s (%.2fx) ov_pooled=%d\n",
           ncpus, tput_none_1, tput_none_16, tput_none_16 / tput_none_1,
           tput_ffi_1, tput_ffi_16, tput_ffi_16 / tput_ffi_1,
           stacks_after_72 - stacks_before_ov);
    /* The throughput comparison needs CPUs that really run in parallel; a container limited by its
       CPU quota shows about 1.0x for any library (the Rust one too), so it is checked only on request. */
    const char *req = getenv("RUL_SHARED_REQUIRE_SCALING");
    if (ncpus >= 2 && req != NULL && req[0] == '1') {
        CHECK(tput_none_16 > tput_none_1, "16t CAP_NONE throughput must strictly exceed 1t");
        CHECK(tput_ffi_16 > tput_ffi_1, "16t CAP_FFI|CAP_DIVERGE throughput must strictly exceed 1t");
    }
    return 0;
}
