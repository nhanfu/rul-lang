/* Br out of two loops and continue: BrIf and Br to several depths */
#include <stdint.h>
#include <stdio.h>
typedef uint64_t u64;
typedef int64_t i64;
#define NOINLINE __attribute__((noinline))
#define A 6364136223846793005ULL
#define B 1442695040888963407ULL

int main(int argc, char **argv) {
  (void)argv;
  u64 s = argc - 1;
  for (i64 i = 0; i < 20000000; i++) {
    i64 j = 0;
    for (;;) {
      j++;
      if (j > 16) break;
      if (((i + j) & 3) == 0) continue;
      if (((i ^ j) & 15) == 7) break;
      s += j;
    }
  }
  printf("%016llx\n", (unsigned long long)s);
  return 0;
}
