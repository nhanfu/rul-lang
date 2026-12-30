/* harness.c: loads a --shared library and calls the exports named on stdin, one call per line:
 *   SYMBOL ARG...     ARG = an integer, or b:N, a caller buffer of N i64 cells (1, 2, 3, ...), passed as pointer and bytes.
 * o:N is a buffer as b:N whose cells are printed after the call.
 * 64 guard cells follow each buffer. Output per call: SYMBOL status=S value=V, then for each buffer "guard=ok" or
 * "guard=BROKEN" (the library wrote past the N cells). Usage: harness LIB < calls */
#include <dlfcn.h>
#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct { int32_t status; uint32_t reserved; int64_t value; } result_t;
typedef result_t (*fn_t)(int64_t, int64_t, int64_t, int64_t, int64_t, int64_t);
enum { GUARD = 64 };

int main(int argc, char **argv) {
    char line[1024];
    void *h = argc == 2 ? dlopen(argv[1], RTLD_NOW | RTLD_LOCAL) : NULL;
    if (!h) { fprintf(stderr, "harness: cannot load the library\n"); return 2; }
    while (fgets(line, sizeof line, stdin)) {
        int64_t a[6] = {0}, *buf[3];
        long len[3];
        int n = 0, nb = 0, show[3] = {0};
        char *sym = strtok(line, " \n"), *t;
        if (!sym) continue;
        while ((t = strtok(NULL, " \n")) && n < 6) {
            if ((strncmp(t, "b:", 2) == 0 || strncmp(t, "o:", 2) == 0) && nb < 3 && n < 5) {
                show[nb] = t[0] == 'o';
                len[nb] = strtol(t + 2, NULL, 10);
                buf[nb] = malloc((len[nb] + GUARD) * 8);
                for (long i = 0; i < len[nb] + GUARD; i++) buf[nb][i] = i < len[nb] ? i + 1 : -77;
                a[n++] = (int64_t)(intptr_t)buf[nb];
                a[n++] = len[nb++] * 8;
            } else a[n++] = strtoll(t, NULL, 10);
        }
        fn_t f = (fn_t)dlsym(h, sym);
        if (!f) { fprintf(stderr, "harness: no symbol %s\n", sym); return 3; }
        result_t r = f(a[0], a[1], a[2], a[3], a[4], a[5]);
        printf("%s status=%" PRId32 " value=%" PRId64, sym, r.status, r.value);
        for (int k = 0; k < nb; k++) {
            int ok = 1;
            for (long i = len[k]; i < len[k] + GUARD; i++) ok &= buf[k][i] == -77;
            printf(" guard=%s", ok ? "ok" : "BROKEN");
            for (long i = 0; show[k] && i < len[k]; i++) printf("%s%" PRId64, i ? "," : " data=", buf[k][i]);
            free(buf[k]);
        }
        printf("\n");
        fflush(stdout);
    }
    return 0;
}
