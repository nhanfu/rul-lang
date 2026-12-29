// runner RUNS PROG ARGS...: median and minimum wall time of one run, in microseconds
#include <stdio.h>
#include <stdlib.h>
#include <time.h>
#include <unistd.h>
#include <fcntl.h>
#include <sys/wait.h>
static int cmp(const void *a, const void *b) { double d = *(const double *)a - *(const double *)b; return d < 0 ? -1 : d > 0; }
int main(int argc, char **argv) {
    int runs = atoi(argv[1]);
    double *t = malloc(runs * sizeof *t);
    int nul = open("/dev/null", O_WRONLY);
    for (int i = 0; i < runs; i++) {
        struct timespec s, e;
        int st;
        clock_gettime(CLOCK_MONOTONIC, &s);
        pid_t p = vfork();
        if (p == 0) { dup2(nul, 1); execv(argv[2], argv + 2); _exit(127); }
        waitpid(p, &st, 0);
        clock_gettime(CLOCK_MONOTONIC, &e);
        if (!WIFEXITED(st) || WEXITSTATUS(st)) { fprintf(stderr, "exit %d\n", WEXITSTATUS(st)); return 1; }
        t[i] = (e.tv_sec - s.tv_sec) * 1e6 + (e.tv_nsec - s.tv_nsec) / 1e3;
    }
    qsort(t, runs, sizeof *t, cmp);
    printf("%.1f %.1f\n", t[runs / 2], t[0]);
    return 0;
}
