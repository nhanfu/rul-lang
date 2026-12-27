/* Many short-lived host threads call one export: each thread gets a runtime block and a Rul stack on its first call,
 * and the block of a thread that has ended is unmapped by a later first call. 400 rounds of 4 threads (1600 blocks)
 * must leave the mapping count of the process bounded: the value is the number of correct calls when the process has
 * at most 64 mappings more than after the first round, else -1. */
#include <dlfcn.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <unistd.h>
typedef struct { int32_t status; uint32_t reserved; int64_t value; } res;
typedef res (*put_t)(int64_t);
typedef res (*get_t)(void);
static put_t put;
static get_t get;
static long right;
static void *run(void *arg) {
    int64_t t = (int64_t)(long)arg;
    for (int i = 0; i < 10; i++) {
        res p = put(t);
        res g = get();
        if (p.status == 0 && g.status == 0 && g.value == t) __sync_fetch_and_add(&right, 1);
    }
    return 0;
}
static long maps(void) {
    long n = 0;
    int c;
    FILE *f = fopen("/proc/self/maps", "r");
    while ((c = fgetc(f)) != EOF) n += c == '\n';
    fclose(f);
    return n;
}
int main(int argc, char **argv) {
    long base = 0;
    if (argc < 2) return 2;
    void *lib = dlopen(argv[1], RTLD_NOW);
    if (!lib) return 2;
    put = (put_t)dlsym(lib, "put");
    get = (get_t)dlsym(lib, "get");
    for (int round = 0; round < 400; round++) {
        pthread_t th[4];
        for (long i = 0; i < 4; i++) pthread_create(&th[i], 0, run, (void *)(i + 1));
        for (int i = 0; i < 4; i++) pthread_join(th[i], 0);
        if (round == 0) base = maps();
    }
    int64_t v = maps() <= base + 64 ? right : -1;
    return write(1, &v, 8) == 8 ? 0 : 1;
}
