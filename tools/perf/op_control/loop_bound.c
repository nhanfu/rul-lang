/* Loop with a @bound (loop fuel, trap 70), entered 400 times; C has no such count */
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
  for (i64 j = 0; j < 400; j++) for (i64 i = 0; i < 999999; i++) s = (s ^ i) * 31;
  printf("%016llx\n", (unsigned long long)s);
  return 0;
}
