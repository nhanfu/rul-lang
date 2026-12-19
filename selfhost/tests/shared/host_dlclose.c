#define _GNU_SOURCE
#include <dlfcn.h>
#include <math.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "cap_none_pool.h"

/* Host threads get 1 MiB stacks: glibc keeps the stacks of finished threads for reuse, and at the
   default 8 MiB (ulimit -s 8192) they would be counted as the library's 8 MiB context stacks. */
static pthread_attr_t *host_attr(void) {
    static pthread_attr_t a;
    static int done = 0;
    if (!done) { pthread_attr_init(&a); pthread_attr_setstacksize(&a, 1 << 20); done = 1; }
    return &a;
}

#define CHECK(cond, msg) do { \
    if (!(cond)) { \
        fprintf(stderr, "DLCLOSE_LEAK FAIL: %s (line %d)\n", (msg), __LINE__); \
        return 1; \
    } \
} while (0)

typedef struct {
    int total_maps;
    int anon_maps;
    int guarded_8m_stacks;
} maps_stats_t;

static maps_stats_t read_maps_stats(void) {
    maps_stats_t st = {0, 0, 0};
    FILE *f = fopen("/proc/self/maps", "r");
    if (!f) return st;
    char line[512];
    while (fgets(line, sizeof(line), f)) {
        st.total_maps++;
        unsigned long long lo = 0, hi = 0;
        char perms[8] = {0};
        unsigned long long off = 0;
        unsigned dev_maj = 0, dev_min = 0;
        unsigned long long inode = 0;
        int n = sscanf(line, "%llx-%llx %7s %llx %x:%x %llu",
                       &lo, &hi, perms, &off, &dev_maj, &dev_min, &inode);
        if (n == 7 && inode == 0 && strchr(line, '/') == NULL && strchr(line, '[') == NULL) {
            st.anon_maps++;
            unsigned long long len = hi - lo;
            /* Private guarded execution stack is exactly 8 MiB (8388608 B) rw-p above its 4 KiB ---p guard. */
            if (len == 8388608ULL && perms[0] == 'r' && perms[1] == 'w') {
                st.guarded_8m_stacks++;
            }
        }
    }
    fclose(f);
    return st;
}

typedef rul_abi_result_t (*fn_scale_t)(const rul_slice_t *, rul_slice_mut_t *, int64_t);
typedef rul_abi_result_t (*fn_i64_1_t)(int64_t);
typedef rul_abi_result_t (*fn_i64_2_t)(int64_t, int64_t);
typedef rul_abi_result_t (*fn_mut_t)(rul_slice_mut_t *);
typedef rul_abi_result_t (*fn_f64_1_t)(double);
typedef rul_abi_result_t (*fn_vec_t)(const rul_slice_t *, int64_t);

typedef struct {
    int tid;
    int mode; /* 0 = cap_none, 1 = rich */
    fn_scale_t f_scale;
    fn_i64_1_t f_plain;
    fn_i64_2_t f_add;
    fn_i64_2_t f_t72;
    fn_mut_t f_t74;
    fn_f64_1_t f_sin;
    fn_f64_1_t f_t70a;
    fn_i64_1_t f_t75;
    fn_vec_t f_vec;
    pthread_barrier_t *bar;
    int err;
} worker_ctx_t;

static void *worker_fn(void *arg) {
    worker_ctx_t *w = (worker_ctx_t *)arg;
    int64_t src[4] = {3, 5, 7, 11};
    int64_t dst[4] = {0, 0, 0, 0};
    rul_slice_t ro = { src, sizeof(src) };
    rul_slice_mut_t mut = { dst, sizeof(dst) };
    pthread_barrier_wait(w->bar);
    for (int i = 0; i < 64; i++) {
        if (w->mode == 0) {
            rul_abi_result_t r = w->f_scale(&ro, &mut, 10);
            if (r.status != RUL_ABI_OK || r.reserved != 0 || r.bits != 260ULL) { w->err = 1; return NULL; }
            r = w->f_plain(10);
            if (r.status != RUL_ABI_OK || r.reserved != 0 || r.bits != 55ULL) { w->err = 2; return NULL; }
            r = w->f_add(w->tid, i);
            if (r.status != RUL_ABI_OK || r.reserved != 0 || r.bits != (uint64_t)(w->tid + i)) { w->err = 3; return NULL; }
            if ((i & 7) == 0) {
                r = w->f_t72(42, 0);
                if (r.status != RUL_TRAP_INT_DIV_ERR || r.reserved != 0 || r.bits != 0ULL) { w->err = 4; return NULL; }
                r = w->f_t74(&mut);
                if (r.status != RUL_TRAP_REGION_OOM || r.reserved != 0 || r.bits != 0ULL) { w->err = 5; return NULL; }
            }
        } else {
            rul_abi_result_t r = w->f_scale(&ro, &mut, 10);
            if (r.status != RUL_ABI_OK || r.reserved != 0 || r.bits != 260ULL) { w->err = 11; return NULL; }
            r = w->f_vec(&ro, i & 7);
            if (r.status != RUL_ABI_OK || r.reserved != 0 || r.bits != (uint64_t)(26 + 4 * (i & 7))) { w->err = 12; return NULL; }
            r = w->f_sin(0.5);
            if (r.status != RUL_ABI_OK || r.reserved != 0) { w->err = 13; return NULL; }
            r = w->f_add(w->tid, i);
            if (r.status != RUL_ABI_OK || r.reserved != 0 || r.bits != (uint64_t)(w->tid + i)) { w->err = 14; return NULL; }
            if ((i & 7) == 0) {
                r = w->f_t70a(NAN);
                if (r.status != RUL_TRAP_CONTRACT_FAILED || r.reserved != 0 || r.bits != 0ULL) { w->err = 15; return NULL; }
                r = w->f_t72(99, 0);
                if (r.status != RUL_TRAP_INT_DIV_ERR || r.reserved != 0 || r.bits != 0ULL) { w->err = 16; return NULL; }
                r = w->f_t74(&mut);
                if (r.status != RUL_TRAP_REGION_OOM || r.reserved != 0 || r.bits != 0ULL) { w->err = 17; return NULL; }
                r = w->f_t75(4500);
                if (r.status != RUL_TRAP_STACK_OVERFLOW || r.reserved != 0 || r.bits != 0ULL) { w->err = 18; return NULL; }
            }
        }
    }
    return NULL;
}

static void *idle_fn(void *arg) { return arg; }

static int run_hotswap_cycles(const char *so_path, int mode) {
    /* Warm up once so any glibc/dlopen/pthread internal arenas settle before measuring baseline. */
    {
        void *hw = dlopen(so_path, RTLD_NOW | RTLD_LOCAL);
        CHECK(hw != NULL, "warmup dlopen");
        fn_i64_2_t f_add = (fn_i64_2_t)dlsym(hw, mode == 0 ? "rul_cap_none_add" : "rul_add_i64");
        CHECK(f_add != NULL, "warmup dlsym");
        rul_abi_result_t r = f_add(1, 2);
        CHECK(r.status == RUL_ABI_OK && r.bits == 3ULL, "warmup call");
        CHECK(dlclose(hw) == 0, "warmup dlclose");
    }

    /* Run one wave of 8 idle host threads first: their stacks stay in glibc's cache and are reused by
       the measured cycles, so they are in the baseline. */
    {
        pthread_t idle[8];
        for (int t = 0; t < 8; t++) CHECK(pthread_create(&idle[t], host_attr(), idle_fn, NULL) == 0, "idle create");
        for (int t = 0; t < 8; t++) CHECK(pthread_join(idle[t], NULL) == 0, "idle join");
    }

    maps_stats_t base = read_maps_stats();
    CHECK(base.total_maps > 0, "read baseline maps");

    for (int cycle = 0; cycle < 5; cycle++) {
        void *h = dlopen(so_path, RTLD_NOW | RTLD_LOCAL);
        CHECK(h != NULL, "cycle dlopen");

        pthread_t threads[8];
        worker_ctx_t ctxs[8];
        pthread_barrier_t bar;
        CHECK(pthread_barrier_init(&bar, NULL, 8) == 0, "barrier init");

        for (int t = 0; t < 8; t++) {
            memset(&ctxs[t], 0, sizeof(ctxs[t]));
            ctxs[t].tid = t;
            ctxs[t].mode = mode;
            ctxs[t].bar = &bar;
            if (mode == 0) {
                ctxs[t].f_scale = (fn_scale_t)dlsym(h, "rul_cap_none_scale_sum");
                ctxs[t].f_plain = (fn_i64_1_t)dlsym(h, "rul_cap_none_plain_sum");
                ctxs[t].f_add = (fn_i64_2_t)dlsym(h, "rul_cap_none_add");
                ctxs[t].f_t72 = (fn_i64_2_t)dlsym(h, "rul_cap_none_trap72");
                ctxs[t].f_t74 = (fn_mut_t)dlsym(h, "rul_cap_none_trap74");
                CHECK(ctxs[t].f_scale && ctxs[t].f_plain && ctxs[t].f_add && ctxs[t].f_t72 && ctxs[t].f_t74,
                      "dlsym cap_none exports");
            } else {
                ctxs[t].f_scale = (fn_scale_t)dlsym(h, "rul_scale_copy_i64");
                ctxs[t].f_vec = (fn_vec_t)dlsym(h, "rul_vec_roundtrip");
                ctxs[t].f_sin = (fn_f64_1_t)dlsym(h, "rul_ffi_sin");
                ctxs[t].f_add = (fn_i64_2_t)dlsym(h, "rul_add_i64");
                ctxs[t].f_t70a = (fn_f64_1_t)dlsym(h, "rul_trap_assert70");
                ctxs[t].f_t72 = (fn_i64_2_t)dlsym(h, "rul_trap_div72");
                ctxs[t].f_t74 = (fn_mut_t)dlsym(h, "rul_trap_grow74");
                ctxs[t].f_t75 = (fn_i64_1_t)dlsym(h, "rul_trap_recurse75");
                CHECK(ctxs[t].f_scale && ctxs[t].f_vec && ctxs[t].f_sin && ctxs[t].f_add &&
                      ctxs[t].f_t70a && ctxs[t].f_t72 && ctxs[t].f_t74 && ctxs[t].f_t75,
                      "dlsym rich exports");
            }
            CHECK(pthread_create(&threads[t], host_attr(), worker_fn, &ctxs[t]) == 0, "pthread_create");
        }
        for (int t = 0; t < 8; t++) {
            CHECK(pthread_join(threads[t], NULL) == 0, "pthread_join");
            CHECK(ctxs[t].err == 0, "worker returned zero error");
        }
        pthread_barrier_destroy(&bar);

        /* While loaded, pooled guarded stacks MUST actually be cached in memory! */
        maps_stats_t during = read_maps_stats();
        CHECK(during.guarded_8m_stacks > base.guarded_8m_stacks,
              "context pool must retain cached 8 MiB guarded stacks while library is loaded");

        /* Unload via dlclose: DT_FINI must reclaim 100% of pooled stacks and meta buffers! */
        CHECK(dlclose(h) == 0, "cycle dlclose");
        maps_stats_t after = read_maps_stats();
        if (after.guarded_8m_stacks != base.guarded_8m_stacks) {
            fprintf(stderr, "STACK VMA LEAK mode=%d cycle=%d: 8M stacks %d -> %d\n",
                    mode, cycle, base.guarded_8m_stacks, after.guarded_8m_stacks);
            return 2;
        }
        if (after.anon_maps > base.anon_maps + 4) {
            fprintf(stderr, "ANON VMA LEAK mode=%d cycle=%d: anon maps %d -> %d\n",
                    mode, cycle, base.anon_maps, after.anon_maps);
            return 3;
        }
    }
    maps_stats_t end = read_maps_stats();
    printf("HOTSWAP_OK mode=%d base_8m=%d end_8m=%d base_anon=%d end_anon=%d\n",
           mode, base.guarded_8m_stacks, end.guarded_8m_stacks, base.anon_maps, end.anon_maps);
    return 0;
}

int main(int argc, char **argv) {
    CHECK(argc == 3, "expected cap_none.so and rich.so paths");
    if (run_hotswap_cycles(argv[1], 0) != 0) return 10;
    if (run_hotswap_cycles(argv[2], 1) != 0) return 11;
    return 0;
}
