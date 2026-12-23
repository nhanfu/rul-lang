/* The caller's buffer is on its own pages and is unmapped after each call that gets it: a later read through an address
 * the library kept is a segmentation fault. The library writes its results into its own regions; the host reads them
 * with the getters. */
#include <dlfcn.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>
typedef struct { int32_t status; uint32_t reserved; int64_t value; } res;
static void *lib;
static res call1(const char *sym, int64_t arg) { return ((res(*)(int64_t))dlsym(lib, sym))(arg); }
static int64_t rd(const char *sym, int64_t arg) { return call1(sym, arg).value; }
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
    /* a null pointer or one address twice is legal when a length is 0: the two slots must not exchange buffers of
     * different element size */
    static int64_t c[8];
    typedef res (*f2)(int64_t *, int64_t, int64_t *, int64_t);
    f2 two = (f2)dlsym(lib, "two"), mix = (f2)dlsym(lib, "mix");
    two(0, 0, 0, 0);
    v += rd("get_out", 0);
    two(c, 0, c, 64);
    v += rd("get_out", 0);
    mix(0, 0, 0, 0);
    v += rd("get_out", 1);
    mix(c, 0, c, 64);
    v += rd("get_out", 1);
    v = v * 10000;
    call1("own_b", 999);
    call1("own_k", 999);
    call1("own_s", 63);
    v += rd("get_b", 999) + rd("get_k", 999) + rd("get_s", 63);
    (void)call1; (void)pages;
    return write(1, &v, 8) == 8 ? 0 : 1;
}
