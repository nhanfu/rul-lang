/* The caller's buffer is on its own pages and is unmapped after each call that gets it: a later write through an address
 * the library kept is a segmentation fault. */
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
static res own(const char *sym, int64_t arg) { return ((res(*)(int64_t))dlsym(lib, sym))(arg); }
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
    v += two(0, 0, 0, 0).value + two(c, 0, c, 64).value;
    v += mix(0, 0, 0, 0).value + mix(c, 0, c, 64).value;
    v = v * 10000 + own("own_b", 999).value + own("own_k", 999).value + own("own_s", 63).value;
    for (int i = 0; i < 8; i++) v += c[i];
    (void)take; (void)own; (void)pages;
    return write(1, &v, 8) == 8 ? 0 : 1;
}
