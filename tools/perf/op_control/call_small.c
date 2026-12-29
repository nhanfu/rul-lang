/* Call of a small function (inlined by both) */
#include <stdint.h>
#include <stdio.h>
typedef uint64_t u64;
typedef int64_t i64;
#define NOINLINE __attribute__((noinline))
#define A 6364136223846793005ULL
#define B 1442695040888963407ULL
static u64 mix(u64 a, u64 b) { return (a ^ b) * 31 + (a >> 7); }

int main(int argc, char **argv) {
  (void)argv;
  u64 s = argc - 1;
  for (i64 i = 0; i < 200000000; i++) s = mix(s, i);
  printf("%016llx\n", (unsigned long long)s);
  return 0;
}
