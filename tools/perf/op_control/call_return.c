/* Return from inside a loop of a callee (a linear search) */
#include <stdint.h>
#include <stdio.h>
typedef uint64_t u64;
typedef int64_t i64;
#define NOINLINE __attribute__((noinline))
#define A 6364136223846793005ULL
#define B 1442695040888963407ULL
static i64 tab[64];
static i64 find(i64 key) { for (i64 k = 0; k < 64; k++) if (tab[k] == key) return k; return -1; }

int main(int argc, char **argv) {
  (void)argv;
  for (i64 k = 0; k < 64; k++) tab[k] = (k * 37) & 63;
  u64 s = argc - 1;
  for (i64 i = 0; i < 10000000; i++) s += find((i * 11 + s) & 63);
  printf("%016llx\n", (unsigned long long)s);
  return 0;
}
