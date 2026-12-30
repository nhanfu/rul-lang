/* CallArg: a call with 4 arguments, not inlined */
#include <stdint.h>
#include <stdio.h>
typedef uint64_t u64;
typedef int64_t i64;
#define NOINLINE __attribute__((noinline))
#define A 6364136223846793005ULL
#define B 1442695040888963407ULL
NOINLINE static u64 four(u64 a, u64 b, u64 c, u64 d) {
  u64 h = (a ^ b) + (c ^ d);
  h = h ^ (h >> 7);
  h = h * 2654435761ULL;
  h = h ^ (h >> 8);
  h = h * 2654435763ULL;
  h = h ^ (h >> 9);
  h = h * 2654435765ULL;
  h = h ^ (h >> 10);
  h = h * 2654435767ULL;
  h = h ^ (h >> 11);
  h = h * 2654435769ULL;
  h = h ^ (h >> 7);
  h = h * 2654435771ULL;
  h = h ^ (h >> 8);
  h = h * 2654435773ULL;
  h = h ^ (h >> 9);
  h = h * 2654435775ULL;
  return h;
}

int main(int argc, char **argv) {
  (void)argv;
  u64 s = argc - 1;
  for (i64 i = 0; i < 30000000; i++) s = four(s, i, s >> 9, i * 3);
  printf("%016llx\n", (unsigned long long)s);
  return 0;
}
