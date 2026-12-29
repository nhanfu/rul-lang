#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
typedef uint64_t u64; typedef uint8_t u8;
#define TRAP(c) do { if (__builtin_expect(c, 0)) exit(71); } while (0)
static u8 a[65536];
static __attribute__((noinline)) u64 find3(u64 from, u64 to, u8 x, u8 y, u8 z) { TRAP(to > 65536 || from > to); while (from < to && a[from] != x && a[from] != y && a[from] != z) from++; return from; }
int main(int argc, char **argv) {
  (void)argv;
  u64 s = (u64)(argc - 1);
  for (u64 k = 0; k < 65536; k++) a[k] = (u8)(97 + k % 13);
  a[65535] = 33;
  for (u64 r = 0; r < 20000; r++) {
    u64 i = r & 15;
    u64 p = find3(i, 65536, 33, 34, 35);
    s = (s + p) ^ (s >> 3);
  }
  printf("%016llx\n", (unsigned long long)s);
  return 0;
}
