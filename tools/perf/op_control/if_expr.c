/* if as a value: If/Else/End with a result */
#include <stdint.h>
#include <stdio.h>
typedef uint64_t u64;
typedef int64_t i64;
#define NOINLINE __attribute__((noinline))
#define A 6364136223846793005ULL
#define B 1442695040888963407ULL

int main(int argc, char **argv) {
  (void)argv;
  u64 x = argc, s = 0;
  for (i64 i = 0; i < 100000000; i++) {
    x = x * A + B;
    u64 v = ((x >> 40) & 1) ? x >> 3 : x >> 7;
    s += v;
  }
  printf("%016llx\n", (unsigned long long)s);
  return 0;
}
