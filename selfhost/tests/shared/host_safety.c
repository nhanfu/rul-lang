#define _GNU_SOURCE
#include <dirent.h>
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#ifdef __APPLE__
#include <mach/mach.h>
#endif
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>
#include "rul_v11_safety.h"

#define CHECK(cond, msg) do { if (!(cond)) { fprintf(stderr, "SAFETY FAIL: %s (line %d, errno=%d)\n", (msg), __LINE__, errno); return 1; } } while (0)

static int count_open_fds(void) {
#ifdef __APPLE__
    DIR *d = opendir("/dev/fd");
#else
    DIR *d = opendir("/proc/self/fd");
#endif
    if (!d) return -1;
    int count = 0;
    struct dirent *ent;
    while ((ent = readdir(d)) != NULL) {
        if (ent->d_name[0] != '.') count++;
    }
    closedir(d);
    return count;
}

static long read_statm_size_pages(void) {
#ifdef __APPLE__
    mach_task_basic_info_data_t info;
    mach_msg_type_number_t count = MACH_TASK_BASIC_INFO_COUNT;
    kern_return_t kr = task_info(
        mach_task_self(),
        MACH_TASK_BASIC_INFO,
        (task_info_t)&info,
        &count);
    if (kr != KERN_SUCCESS) return -1;
    long pg = sysconf(_SC_PAGESIZE);
    uint64_t pg_u64 = (pg > 0) ? (uint64_t)pg : 16384ULL;
    return (long)(info.virtual_size / pg_u64);
#else
    FILE *f = fopen("/proc/self/statm", "r");
    if (!f) return -1;
    long size = -1;
    if (fscanf(f, "%ld", &size) != 1) size = -1;
    fclose(f);
    return size;
#endif
}

int main(int argc, char **argv) {
    CHECK(argc == 2, "expected .so path");
    void *h = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
    if (!h) {
        fprintf(stderr, "dlopen failed: %s\n", dlerror());
        return 2;
    }

    typedef rul_abi_result_t (*fn_void_t)(void);
    typedef rul_abi_result_t (*fn_mut_t)(rul_slice_mut_t *);
    typedef rul_abi_result_t (*fn_i64_t)(int64_t);
    typedef rul_abi_result_t (*fn_argv_t)(rul_slice_mut_t *, int64_t, int64_t, int64_t);

    fn_void_t f_ep_ok    = (fn_void_t)dlsym(h, "rul_open_epoll_no_leak");
    fn_void_t f_ep_trap  = (fn_void_t)dlsym(h, "rul_open_epoll_trap72");
    fn_mut_t  f_mv_pin   = (fn_mut_t)dlsym(h, "rul_move_pinned_src");
    fn_mut_t  f_ch_pin   = (fn_mut_t)dlsym(h, "rul_chan_send_pinned");
    fn_mut_t  f_ch_cl    = (fn_mut_t)dlsym(h, "rul_chan_closed_send_pinned");
    fn_mut_t  f_ch_try   = (fn_mut_t)dlsym(h, "rul_chan_trysend_pinned");
    fn_void_t f_ch_qok   = (fn_void_t)dlsym(h, "rul_chan_queue_no_leak");
    fn_void_t f_ch_qtrap = (fn_void_t)dlsym(h, "rul_chan_queue_trap72");
    fn_i64_t  f_argc     = (fn_i64_t)dlsym(h, "rul_sys_argc");
    fn_argv_t f_argv     = (fn_argv_t)dlsym(h, "rul_sys_argv");
    fn_i64_t  f_ind76    = (fn_i64_t)dlsym(h, "rul_trap_indirect76");
    CHECK(f_ep_ok && f_ep_trap && f_mv_pin && f_ch_pin && f_ch_cl && f_ch_try &&
          f_ch_qok && f_ch_qtrap && f_argc && f_argv && f_ind76, "dlsym safety exports");

    /* 1. VFD cleanup epilogue: host sentinel pipe FDs stay open AND guest epoll FDs are closed! */
    int host_pipe[2] = {-1, -1};
    CHECK(pipe(host_pipe) == 0, "create host sentinel pipe");
    int fds_before = count_open_fds();
    CHECK(fds_before > 0, "count_open_fds before");
    for (int i = 0; i < 20; i++) {
        rul_abi_result_t r = f_ep_ok();
        CHECK(r.status == RUL_ABI_OK && r.reserved == 0 && (int64_t)r.bits >= 3, "epoll ok");
        rul_abi_result_t t = f_ep_trap();
        CHECK(t.status == RUL_TRAP_INT_DIV_ERR && t.reserved == 0 && t.bits == 0, "epoll trap 72");
    }
    CHECK(fcntl(host_pipe[0], F_GETFD) >= 0, "host pipe[0] must NOT be closed by VFD epilogue");
    CHECK(fcntl(host_pipe[1], F_GETFD) >= 0, "host pipe[1] must NOT be closed by VFD epilogue");
    int fds_after = count_open_fds();
    CHECK(fds_after == fds_before, "guest epoll FDs must be closed (zero FD leak)");
    close(host_pipe[0]);
    close(host_pipe[1]);

    /* 2. Pinned caller-buffer guards on RegionMove and ChanKind::Region:
       Allocate a dedicated mmap page so any accidental SYS_munmap is caught by mincore AND value check. */
    long raw_pg = sysconf(_SC_PAGESIZE);
    size_t page_sz = (raw_pg > 0) ? (size_t)raw_pg : 4096U;
    void *caller_page = mmap(NULL, page_sz, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    CHECK(caller_page != MAP_FAILED, "mmap caller_page");
    uint64_t *caller_words = (uint64_t *)caller_page;
    caller_words[0] = 0x1122334455667788ULL;
    caller_words[1] = 0xAABBCCDDEEFF0011ULL;
    rul_slice_mut_t pinned_s = { caller_page, 16 };
#ifdef __APPLE__
    char vec_byte = 0;
#else
    unsigned char vec_byte = 0;
#endif

    fn_mut_t pinned_probes[4] = { f_mv_pin, f_ch_pin, f_ch_cl, f_ch_try };
    for (int i = 0; i < 4; i++) {
        rul_abi_result_t r = pinned_probes[i](&pinned_s);
        CHECK(r.status == RUL_TRAP_REGION_OOM && r.reserved == 0 && r.bits == 0, "pinned probe must trap 74");
        CHECK(mincore(caller_page, page_sz, &vec_byte) == 0, "caller page must remain mapped after pinned trap");
        CHECK(caller_words[0] == 0x1122334455667788ULL && caller_words[1] == 0xAABBCCDDEEFF0011ULL,
              "caller page contents must remain untouched");
    }
    munmap(caller_page, page_sz);

    /* 3. Queued ChanKind::Region buffer draining: 100 normal + 100 trapped calls -> zero page leaks! */
    /* Warm up once so any lazy loader allocations settle before baseline measurement. */
    CHECK(f_ch_qok().status == RUL_ABI_OK, "warmup chan queue ok");
    CHECK(f_ch_qtrap().status == RUL_TRAP_INT_DIV_ERR, "warmup chan queue trap");
    long pages_before = read_statm_size_pages();
    CHECK(pages_before > 0, "read statm before");
    for (int i = 0; i < 100; i++) {
        rul_abi_result_t r = f_ch_qok();
        CHECK(r.status == RUL_ABI_OK && r.reserved == 0 && r.bits == 0, "chan queue ok");
        rul_abi_result_t t = f_ch_qtrap();
        CHECK(t.status == RUL_TRAP_INT_DIV_ERR && t.reserved == 0 && t.bits == 0, "chan queue trap");
    }
    long pages_after = read_statm_size_pages();
    CHECK(pages_after > 0, "read statm after");
    if (pages_after > pages_before + 8) {
        fprintf(stderr, "CHAN REGION LEAK: statm pages grew from %ld to %ld across 200 calls\n",
                pages_before, pages_after);
        return 3;
    }

    /* 4. SysArgc / SysArgv zero-argc isolation (no host stack leak or SIGSEGV). */
    rul_abi_result_t r_argc = f_argc(42);
    CHECK(r_argc.status == RUL_ABI_OK && r_argc.reserved == 0 && r_argc.bits == 0ULL, "SysArgc(42) == 0");

    uint8_t argv_buf[32];
    memset(argv_buf, 0x5A, sizeof(argv_buf));
    rul_slice_mut_t argv_s = { argv_buf, sizeof(argv_buf) };
    rul_abi_result_t r_argv = f_argv(&argv_s, 0, 16, (int64_t)0xdeadbeefLL);
    CHECK(r_argv.status == RUL_ABI_OK && r_argv.reserved == 0 && r_argv.bits == (uint64_t)(int64_t)-22,
          "SysArgv returns -EINVAL (-22) without SIGSEGV");
    CHECK(argv_buf[0] == 0x5A, "SysArgv leaves caller buffer untouched on -EINVAL");

    /* 5. CallIndirect OOB trap 76 (completing traps 70..=76). */
    rul_abi_result_t r_ind_ok = f_ind76(0);
    CHECK(r_ind_ok.status == RUL_ABI_OK && r_ind_ok.reserved == 0 && r_ind_ok.bits == 77ULL, "CallIndirect valid");
    rul_abi_result_t r_ind_oob = f_ind76(99);
    CHECK(r_ind_oob.status == RUL_TRAP_INDIRECT_CALL_OOB && r_ind_oob.reserved == 0 && r_ind_oob.bits == 0ULL,
          "CallIndirect OOB trap 76");

    dlclose(h);
    printf("SAFETY_REGRESSIONS_OK fds=%d->%d pages=%ld->%ld\n",
           fds_before, fds_after, pages_before, pages_after);
    return 0;
}
