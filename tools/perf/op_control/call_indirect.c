/* CallIndirect through a table of 4, unpredictable entry */
#include <stdint.h>
#include <stdio.h>
typedef uint64_t u64;
typedef int64_t i64;
#define NOINLINE __attribute__((noinline))
#define A 6364136223846793005ULL
#define B 1442695040888963407ULL
static u64 op0(u64 a, u64 b) { return a + b; }
static u64 op1(u64 a, u64 b) { return a ^ (b << 3); }
static u64 op2(u64 a, u64 b) { return a * 31 + b; }
static u64 op3(u64 a, u64 b) { return a - (b >> 2); }
static u64 (*const volatile ops[4])(u64, u64) = {op0, op1, op2, op3};

int main(int argc, char **argv) {
  (void)argv;
  u64 x = argc, s = 0;
  for (i64 i = 0; i < 40000000; i++) {
    x = x * A + B;
    s = ops[(x >> 40) & 3](s, i);
  }
  printf("%016llx\n", (unsigned long long)s);
  return 0;
}
