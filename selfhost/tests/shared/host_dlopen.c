#ifdef _WIN32
#include <windows.h>
#define dlopen(p, f) ((void *)LoadLibraryA(p))
#define dlsym(h, s) ((void *)GetProcAddress((HMODULE)(h), (s)))
#define dlclose(h) FreeLibrary((HMODULE)(h))
#define dlerror() "LoadLibraryA/GetProcAddress failed"
#else
#include <dlfcn.h>
#endif
#include <math.h>
#ifdef __APPLE__
#include <mach/mach.h>
#include <mach/mach_vm.h>
#endif
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "rul_v11_test.h"

static int count_proc_maps_lines(void) {
#ifdef _WIN32
    DWORD hcnt = 0;
    if (!GetProcessHandleCount(GetCurrentProcess(), &hcnt)) return 1;
    return (int)hcnt;
#elif defined(__APPLE__)
    mach_vm_address_t addr = 0;
    mach_vm_size_t size = 0;
    int lines = 0;
    for (;;) {
        vm_region_basic_info_data_64_t info;
        mach_msg_type_number_t count = VM_REGION_BASIC_INFO_COUNT_64;
        mach_port_t obj = MACH_PORT_NULL;
        kern_return_t kr = mach_vm_region(
            mach_task_self(),
            &addr,
            &size,
            VM_REGION_BASIC_INFO_64,
            (vm_region_info_t)&info,
            &count,
            &obj);
        if (kr != KERN_SUCCESS) break;
        if (obj != MACH_PORT_NULL) mach_port_deallocate(mach_task_self(), obj);
        lines++;
        if (addr + size < addr) break;
        addr += size;
    }
    return lines;
#else
    FILE *f = fopen("/proc/self/maps", "r");
    if (!f) return -1;
    int lines = 0;
    int c;
    while ((c = fgetc(f)) != EOF) {
        if (c == '\n') lines++;
    }
    fclose(f);
    return lines;
#endif
}

static uint64_t f64_to_bits(double v) {
    uint64_t b = 0;
    memcpy(&b, &v, sizeof(b));
    return b;
}

#define CHECK(cond, msg) do { if (!(cond)) { fprintf(stderr, "FAIL: %s (line %d)\n", (msg), __LINE__); return 1; } } while (0)

int main(int argc, char **argv) {
    CHECK(argc == 2, "expected .so path");
    void *h = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
    if (!h) {
        fprintf(stderr, "dlopen failed: %s\n", dlerror());
        return 2;
    }

    typedef rul_abi_result_t (*fn_add_t)(int64_t, int64_t);
    typedef rul_abi_result_t (*fn_mix_t)(double, int64_t);
    typedef rul_abi_result_t (*fn_fill_t)(rul_slice_mut_t *, int64_t);
    typedef rul_abi_result_t (*fn_scale_t)(const rul_slice_t *, rul_slice_mut_t *, int64_t);
    typedef rul_abi_result_t (*fn_simd_t)(const rul_slice_t *, rul_slice_mut_t *, double);
    typedef rul_abi_result_t (*fn_vec_t)(const rul_slice_t *, int64_t);
    typedef rul_abi_result_t (*fn_sin_t)(double);
    typedef rul_abi_result_t (*fn_t70a_t)(double);
    typedef rul_abi_result_t (*fn_t70b_t)(int64_t);
    typedef rul_abi_result_t (*fn_t71_t)(const rul_slice_t *, int64_t);
    typedef rul_abi_result_t (*fn_t72_t)(int64_t, int64_t);
    typedef rul_abi_result_t (*fn_t73_t)(double);
    typedef rul_abi_result_t (*fn_t74_t)(rul_slice_mut_t *);
    typedef rul_abi_result_t (*fn_t75_t)(int64_t);

    fn_add_t   f_add   = (fn_add_t)dlsym(h, "rul_add_i64");
    fn_mix_t   f_mix   = (fn_mix_t)dlsym(h, "rul_mix_f64");
    fn_fill_t  f_fill  = (fn_fill_t)dlsym(h, "rul_fill_void");
    fn_scale_t f_scale = (fn_scale_t)dlsym(h, "rul_scale_copy_i64");
    fn_simd_t  f_simd  = (fn_simd_t)dlsym(h, "rul_simd_scale_f64");
    fn_vec_t   f_vec   = (fn_vec_t)dlsym(h, "rul_vec_roundtrip");
    fn_sin_t   f_sin   = (fn_sin_t)dlsym(h, "rul_ffi_sin");
    fn_t70a_t  f_t70a  = (fn_t70a_t)dlsym(h, "rul_trap_assert70");
    fn_t70b_t  f_t70b  = (fn_t70b_t)dlsym(h, "rul_trap_loop70");
    fn_t71_t   f_t71   = (fn_t71_t)dlsym(h, "rul_trap_oob71");
    fn_t72_t   f_t72   = (fn_t72_t)dlsym(h, "rul_trap_div72");
    fn_t73_t   f_t73   = (fn_t73_t)dlsym(h, "rul_trap_cast73");
    fn_t74_t   f_t74g  = (fn_t74_t)dlsym(h, "rul_trap_grow74");
    fn_t74_t   f_t74f  = (fn_t74_t)dlsym(h, "rul_trap_free74");
    fn_t75_t   f_t75   = (fn_t75_t)dlsym(h, "rul_trap_recurse75");

    CHECK(f_add && f_mix && f_fill && f_scale && f_simd && f_vec && f_sin, "dlsym normal fns");
    CHECK(f_t70a && f_t70b && f_t71 && f_t72 && f_t73 && f_t74g && f_t74f && f_t75, "dlsym trap fns");

    /* 1. Normal scalar, buffer, AVX2/NEON SIMD, stdlib/vec, CAP_FFI calls matching Tier 0 bit-for-bit */
    rul_abi_result_t r = f_add(19, 23);
    CHECK(r.status == RUL_ABI_OK && r.reserved == 0 && r.bits == 42ULL, "rul_add_i64");

    r = f_mix(2.5, 4);
    CHECK(r.status == RUL_ABI_OK && r.reserved == 0 && r.bits == f64_to_bits(11.5), "rul_mix_f64");

    int64_t fill_arr[4] = {0, 0, 0, 0};
    rul_slice_mut_t fill_s = { fill_arr, sizeof(fill_arr) };
    r = f_fill(&fill_s, 100);
    CHECK(r.status == RUL_ABI_OK && r.reserved == 0 && r.bits == 0, "rul_fill_void");
    CHECK(fill_arr[0] == 100 && fill_arr[1] == 101 && fill_arr[2] == 102 && fill_arr[3] == 103, "rul_fill_void values");

    int64_t src_i[4] = {3, 5, 7, 11};
    int64_t dst_i[4] = {0, 0, 0, 0};
    rul_slice_t ro_i = { src_i, sizeof(src_i) };
    rul_slice_mut_t mut_i = { dst_i, sizeof(dst_i) };
    r = f_scale(&ro_i, &mut_i, 10);
    CHECK(r.status == RUL_ABI_OK && r.reserved == 0 && r.bits == 260ULL, "rul_scale_copy_i64");
    CHECK(dst_i[0] == 30 && dst_i[1] == 50 && dst_i[2] == 70 && dst_i[3] == 110, "rul_scale_copy_i64 mut");

    double src_f[8] = {1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 7.0, 8.0};
    double dst_f[8] = {0};
    rul_slice_t ro_f = { src_f, sizeof(src_f) };
    rul_slice_mut_t mut_f = { dst_f, sizeof(dst_f) };
    r = f_simd(&ro_f, &mut_f, 2.5);
    CHECK(r.status == RUL_ABI_OK && r.reserved == 0 && r.bits == f64_to_bits(90.0), "rul_simd_scale_f64");
    CHECK(dst_f[0] == 2.5 && dst_f[7] == 20.0, "rul_simd_scale_f64 mut");

    r = f_vec(&ro_i, 1);
    CHECK(r.status == RUL_ABI_OK && r.reserved == 0 && r.bits == 30ULL, "rul_vec_roundtrip");

    r = f_sin(1.0);
    CHECK(r.status == RUL_ABI_OK && r.reserved == 0 && r.bits == f64_to_bits(sin(1.0)), "rul_ffi_sin bit parity");

    /* Empty zero-length buffer allowed when min_len == 0 */
    rul_slice_mut_t empty_s = { NULL, 0 };
    r = f_fill(&empty_s, 7);
    CHECK(r.status == RUL_ABI_OK && r.reserved == 0 && r.bits == 0, "empty zero-len slice");

    /* 2. Negative ABI argument validation (-1, -2, -3, -4) */
    r = f_t71(NULL, 0);
    CHECK(r.status == RUL_ABI_ERR_NULL_DESC && r.reserved == 0 && r.bits == 0, "err -1 null desc");

    rul_slice_t null_ptr_s = { NULL, 8 };
    r = f_t71(&null_ptr_s, 0);
    CHECK(r.status == RUL_ABI_ERR_BAD_PTR && r.reserved == 0 && r.bits == 0, "err -2 null ptr");

    uint8_t raw_bytes[24];
    rul_slice_t unaligned_s = { raw_bytes + 1, 8 };
    r = f_t71(&unaligned_s, 0);
    CHECK(r.status == RUL_ABI_ERR_BAD_PTR && r.reserved == 0 && r.bits == 0, "err -2 unaligned ptr");

    rul_slice_t overflow_s = { (const void *)(uintptr_t)0xFFFFFFFFFFFFFFF8ULL, 16 };
    r = f_t71(&overflow_s, 0);
    CHECK(r.status == RUL_ABI_ERR_BAD_PTR && r.reserved == 0 && r.bits == 0, "err -2 ptr+len overflow");

    rul_slice_t bad_mod_s = { src_i, 7 };
    r = f_t71(&bad_mod_s, 0);
    CHECK(r.status == RUL_ABI_ERR_BOUNDS && r.reserved == 0 && r.bits == 0, "err -3 byte_len % 8");

    double short_f[2] = {1.0, 2.0};
    rul_slice_t too_short_f = { short_f, sizeof(short_f) };
    r = f_simd(&too_short_f, &mut_f, 1.0);
    CHECK(r.status == RUL_ABI_ERR_BOUNDS && r.reserved == 0 && r.bits == 0, "err -3 < min_len");

    rul_slice_t too_long_s = { src_i, 1025 * 8 };
    r = f_t71(&too_long_s, 0);
    CHECK(r.status == RUL_ABI_ERR_BOUNDS && r.reserved == 0 && r.bits == 0, "err -3 > max_len");

    rul_slice_t ov_ro = { src_i, 24 };
    rul_slice_mut_t ov_mut = { src_i + 1, 24 };
    r = f_scale(&ov_ro, &ov_mut, 2);
    CHECK(r.status == RUL_ABI_ERR_OVERLAP && r.reserved == 0 && r.bits == 0, "err -4 overlap");

    /* 3. Runtime traps (70, 71, 72, 73, 74, 75) returning cleanly without killing host */
    r = f_t70a(NAN);
    CHECK(r.status == RUL_TRAP_CONTRACT_FAILED && r.reserved == 0 && r.bits == 0, "trap 70 AssertContract");

    r = f_t70b(10);
    CHECK(r.status == RUL_TRAP_CONTRACT_FAILED && r.reserved == 0 && r.bits == 0, "trap 70 LoopBound");

    r = f_t71(&ro_i, 99);
    CHECK(r.status == RUL_TRAP_BOUNDS_OOB && r.reserved == 0 && r.bits == 0, "trap 71 RegionLoad OOB");

    r = f_t72(10, 0);
    CHECK(r.status == RUL_TRAP_INT_DIV_ERR && r.reserved == 0 && r.bits == 0, "trap 72 div-by-zero");

    r = f_t73(NAN);
    CHECK(r.status == RUL_TRAP_CAST_ERR && r.reserved == 0 && r.bits == 0, "trap 73 cast NaN");

    r = f_t74g(&mut_i);
    CHECK(r.status == RUL_TRAP_REGION_OOM && r.reserved == 0 && r.bits == 0, "trap 74 pinned RegionGrow");

    r = f_t74f(&mut_i);
    CHECK(r.status == RUL_TRAP_REGION_OOM && r.reserved == 0 && r.bits == 0, "trap 74 pinned RegionFree");

    r = f_t75(5000);
    CHECK(r.status == RUL_TRAP_STACK_OVERFLOW && r.reserved == 0 && r.bits == 0, "trap 75 recursion budget");

    /* Subsequent valid call right after all traps MUST succeed */
    r = f_add(1000, 337);
    CHECK(r.status == RUL_ABI_OK && r.reserved == 0 && r.bits == 1337ULL, "post-trap valid call");

    /* 4. Zero-leak /proc/self/maps check across 200 alternating normal + vec + trap calls */
    int maps_before = count_proc_maps_lines();
    CHECK(maps_before > 0, "read /proc/self/maps before");
    for (int i = 0; i < 40; i++) {
        r = f_vec(&ro_i, i);
        CHECK(r.status == RUL_ABI_OK && r.bits == (uint64_t)(26 + 4 * i), "loop vec ok");
        r = f_simd(&ro_f, &mut_f, 2.0);
        CHECK(r.status == RUL_ABI_OK && r.bits == f64_to_bits(72.0), "loop simd ok");
        r = f_t70a(NAN);
        CHECK(r.status == RUL_TRAP_CONTRACT_FAILED, "loop trap 70");
        r = f_t71(&ro_i, 50);
        CHECK(r.status == RUL_TRAP_BOUNDS_OOB, "loop trap 71");
        r = f_t75(4500);
        CHECK(r.status == RUL_TRAP_STACK_OVERFLOW, "loop trap 75");
    }
    int maps_after = count_proc_maps_lines();
    CHECK(maps_after > 0, "read /proc/self/maps after");
    if (maps_after > maps_before + 2) {
        fprintf(stderr, "LEAK DETECTED: /proc/self/maps grew from %d to %d after 200 calls\n", maps_before, maps_after);
        return 3;
    }

    dlclose(h);
    printf("DLOPEN_OK maps_before=%d maps_after=%d\n", maps_before, maps_after);
    return 0;
}
