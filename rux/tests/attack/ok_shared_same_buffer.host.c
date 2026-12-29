/* Two host threads pass the same writable buffer (buf_mut) to one export at once: the export holds the slot as owned
 * for the call. Each call works on its own copy (rux/x6/dyn.rux sh_copy_in), so both run; the shared cells end as one
 * of the two values.
 * The value is the number of calls that returned status 0. */
#include <dlfcn.h>
#include <pthread.h>
#include <stdint.h>
#include <unistd.h>
typedef struct { int32_t status; uint32_t reserved; int64_t value; } res;
typedef res (*f_t)(int64_t *, int64_t, int64_t);
static f_t first;
static long ran;
static int64_t shared_buf[4];
static void *run(void *arg) {
    int64_t t = (int64_t)(long)arg;
    for (int i = 0; i < 20000; i++) {
        res r = first(shared_buf, sizeof shared_buf, t);
        if (r.status == 0) __sync_fetch_and_add(&ran, 1);
    }
    return 0;
}
int main(int argc, char **argv) {
    pthread_t a, b;
    if (argc < 2) return 2;
    void *lib = dlopen(argv[1], RTLD_NOW);
    if (!lib) return 2;
    first = (f_t)dlsym(lib, "first");
    pthread_create(&a, 0, run, (void *)1L);
    pthread_create(&b, 0, run, (void *)2L);
    pthread_join(a, 0);
    pthread_join(b, 0);
    int64_t v = ran;
    return write(1, &v, 8) == 8 ? 0 : 1;
}
