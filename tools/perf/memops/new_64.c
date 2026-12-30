#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
typedef uint64_t u64; typedef uint8_t u8;
#define TRAP(c) do { if (__builtin_expect(c, 0)) exit(71); } while (0)
static u64 a[64];
int main(int argc, char **argv) {
  (void)argv;
  u64 s = (u64)(argc - 1);
  for (u64 r = 0; r < 5000000; r++) {
    memset(a, 0, 64 * sizeof a[0]); __asm__ volatile("" ::: "memory");
    a[r & 63] = (u64)r;
    __asm__ volatile("" ::: "memory");
    s = s + a[(r * 7) & 63];
  }
  printf("%016llx\n", (unsigned long long)s);
  return 0;
}
