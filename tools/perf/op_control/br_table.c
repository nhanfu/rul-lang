/* BrTable: a switch of 8 arms on unpredictable values */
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
  for (u64 i = 0; i < 50000000; i++) {
    x = x * A + B;
    u64 op = (x >> 40) & 7;
    switch (op) {
    case 0: s += i; break;
    case 1: s ^= s << 7; break;
    case 2: s = s * 3 + 1; break;
    case 3: s -= i >> 2; break;
    case 4: s ^= s >> 11; break;
    case 5: s += 40503; break;
    case 6: s |= 1; break;
    default: s *= 2654435761ULL; break;
    }
  }
  printf("%016llx\n", (unsigned long long)s);
  return 0;
}
