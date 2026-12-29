#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
typedef uint64_t u64; typedef uint8_t u8;
#define TRAP(c) do { if (__builtin_expect(c, 0)) exit(71); } while (0)
static u8 a[4096]; static u64 n;
int main(int argc, char **argv) {
  (void)argv;
  u64 s = (u64)(argc - 1);
  n = 4096 + s; TRAP(n > 4096);
  for (u64 k = 0; k < 4096; k++) a[k] = (u8)(k * 31 + 7);
  for (u64 r = 0; r < 20000; r++) {
    for (u64 i = 0; i < 4096; i += 1) {
      s = (s + a[i]) ^ (s >> 3);
    }
    s ^= r;
  }
  printf("%016llx\n", (unsigned long long)s);
  return 0;
}
