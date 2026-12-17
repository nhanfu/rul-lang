/* harness.c: dlopen a Rul shared library and call every export named on stdin.
 * Input lines: "<c_symbol> <i64 arg>..." (up to 6 integer arguments). Output per line:
 * "<c_symbol> status=<s> reserved=<r> bits=<hex>". Built by mkgold.sh and check_m7.sh.
 * Usage: harness <lib.so> < calls */
#include <dlfcn.h>
#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct { int32_t status; uint32_t reserved; uint64_t bits; } rul_abi_result_t;
typedef rul_abi_result_t (*fn6_t)(int64_t, int64_t, int64_t, int64_t, int64_t, int64_t);

int main(int argc, char **argv) {
    if (argc != 2) { fprintf(stderr, "usage: harness <lib.so> < calls\n"); return 2; }
    void *h = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
    if (!h) { fprintf(stderr, "dlopen: %s\n", dlerror()); return 3; }
    char line[1024];
    while (fgets(line, sizeof line, stdin)) {
        char *p = line, *sym = NULL, *tok;
        int64_t a[6] = {0, 0, 0, 0, 0, 0};
        int n = 0;
        size_t len = strlen(line);
        if (len && line[len - 1] == '\n') line[len - 1] = '\0';
        if (!*line) continue;
        sym = strtok(p, " ");
        while ((tok = strtok(NULL, " ")) != NULL) {
            if (n >= 6) { fprintf(stderr, "too many arguments\n"); return 4; }
            a[n++] = strtoll(tok, NULL, 10);
        }
        fn6_t f = (fn6_t)dlsym(h, sym);
        if (!f) { fprintf(stderr, "dlsym %s: %s\n", sym, dlerror()); return 5; }
        rul_abi_result_t r = f(a[0], a[1], a[2], a[3], a[4], a[5]);
        printf("%s status=%" PRId32 " reserved=%" PRIu32 " bits=%016" PRIx64 "\n", sym, r.status, r.reserved, r.bits);
    }
    dlclose(h);
    return 0;
}
