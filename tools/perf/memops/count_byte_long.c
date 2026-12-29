#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
typedef uint64_t u64; typedef uint8_t u8;
#define TRAP(c) do { if (__builtin_expect(c, 0)) exit(71); } while (0)
static u8 a[65536];
static __attribute__((noinline)) u64 count(u64 from, u64 to, u8 c) { TRAP(to > 65536 || from > to); u64 n = 0; for (; from < to; from++) n += a[from] == c; return n; }
int main(int argc, char **argv) {
  (void)argv;
  u64 s = (u64)(argc - 1);
  for (u64 k = 0; k < 65536; k++) a[k] = (u8)(97 + k % 13);
  a[65535] = 33;
  for (u64 r = 0; r < 20000; r++) {
    u64 i = r & 15;
    u64 p = count(i, 65536, 97);
    s = (s + p) ^ (s >> 3);
  }
  printf("%016llx\n", (unsigned long long)s);
  return 0;
}
