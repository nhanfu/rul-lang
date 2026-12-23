/* The caller's buffer is on its own pages and is unmapped after each call that gets it: a later read through an address
 * the library kept is a segmentation fault. The library writes its results into its own regions; the host reads them
 * with get_out and get_b. */
#include <dlfcn.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>
typedef struct { int32_t status; uint32_t reserved; int64_t value; } res;
static void *lib;
static res take(const char *sym, int64_t cells, int64_t arg) {
    int64_t *p = mmap(0, 8192, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    p[0] = 7;
    res r = ((res(*)(int64_t *, int64_t, int64_t))dlsym(lib, sym))(p, cells * 8, arg);
    munmap(p, 8192);
    return r;
}
static res call1(const char *sym, int64_t arg) { return ((res(*)(int64_t))dlsym(lib, sym))(arg); }
static long pages(void) {
    long n = 0;
    FILE *f = fopen("/proc/self/statm", "r");
    if (fscanf(f, "%ld", &n) != 1) n = -1;
    fclose(f);
    return n;
}
int main(int argc, char **argv) {
    int64_t v = 0;
    if (argc != 2 || !(lib = dlopen(argv[1], RTLD_NOW))) return 2;
    res r = take("bad", 1000, 1000);
    v = r.status * 10000;
    call1("own_b", 9);
    v += call1("get_b", 9).value;
    take("bad", 4, 0);
    v += call1("get_out", 0).value;
    (void)take; (void)call1; (void)pages;
    return write(1, &v, 8) == 8 ? 0 : 1;
}
