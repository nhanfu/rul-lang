/* If without Else that updates one local, unpredictable (a running minimum of noise) */
#include <stdint.h>
#include <stdio.h>
typedef uint64_t u64;
typedef int64_t i64;
#define NOINLINE __attribute__((noinline))
#define A 6364136223846793005ULL
#define B 1442695040888963407ULL

int main(int argc, char **argv) {
  (void)argv;
  u64 x = argc, s = 0; i64 m = 0;
  for (i64 i = 0; i < 100000000; i++) {
    x = x * A + B;
    i64 v = x >> 34;
    if (v < m) m = v;
    if ((x >> 50) & 1) m += 100000;
    s += m;
  }
  printf("%016llx\n", (unsigned long long)s);
  return 0;
}
