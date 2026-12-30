/* Call of a small function that holds a loop */
#include <stdint.h>
#include <stdio.h>
typedef uint64_t u64;
typedef int64_t i64;
#define NOINLINE __attribute__((noinline))
#define A 6364136223846793005ULL
#define B 1442695040888963407ULL
static u64 steps(u64 a, i64 n) { u64 h = a; for (i64 k = 0; k < n; k++) h = (h ^ k) * 31; return h; }

int main(int argc, char **argv) {
  (void)argv;
  u64 s = argc - 1;
  for (i64 i = 0; i < 40000000; i++) s = steps(s, i & 7);
  printf("%016llx\n", (unsigned long long)s);
  return 0;
}
