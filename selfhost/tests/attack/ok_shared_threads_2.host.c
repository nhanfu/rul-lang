/* Host threads call one export at once. Each thread puts its own value with put and reads it back with get: the
 * library's regions are per thread, so get must return the value that the thread put. argv[2] is the thread count
 * (default NTHREADS, 2). The value is the number of correct put/get pairs. */
#include <dlfcn.h>
#include <pthread.h>
#include <stdint.h>
#include <stdlib.h>
#include <unistd.h>
#ifndef NTHREADS
#define NTHREADS 2
#endif
typedef struct { int32_t status; uint32_t reserved; int64_t value; } res;
typedef res (*put_t)(int64_t);
typedef res (*get_t)(void);
static put_t put;
static get_t get;
static long right;
static void *run(void *arg) {
    int64_t t = (int64_t)(long)arg;
    for (int i = 0; i < 20000; i++) {
        res p = put(t);
        res g = get();
        if (p.status == 0 && g.status == 0 && g.value == t) __sync_fetch_and_add(&right, 1);
    }
    return 0;
}
int main(int argc, char **argv) {
    pthread_t th[64];
    int n = argc > 2 ? atoi(argv[2]) : NTHREADS;
    if (argc < 2 || n < 1 || n > 64) return 2;
    void *lib = dlopen(argv[1], RTLD_NOW);
    if (!lib) return 2;
    put = (put_t)dlsym(lib, "put");
    get = (get_t)dlsym(lib, "get");
    for (long i = 0; i < n; i++) pthread_create(&th[i], 0, run, (void *)(i + 1));
    for (int i = 0; i < n; i++) pthread_join(th[i], 0);
    int64_t v = right;
    return write(1, &v, 8) == 8 ? 0 : 1;
}
