/* CallIndirect to the same entry every time (predictable) */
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
  u64 s = 0;
  u64 k = (argc - 1) & 3;
  for (i64 i = 0; i < 100000000; i++) s = ops[k](s, i);
  printf("%016llx\n", (unsigned long long)s);
  return 0;
}
