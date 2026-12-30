#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
typedef uint64_t u64; typedef uint8_t u8;
#define TRAP(c) do { if (__builtin_expect(c, 0)) exit(71); } while (0)
static const u8 k[64] = "abcdefghijklmnopqrstuvwxyz0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ-_";
int main(int argc, char **argv) {
  (void)argv;
  u64 s = (u64)(argc - 1);
  for (u64 r = 0; r < 20000; r++) {
    for (u64 i = 0; i < 4096; i += 1) {
      s = (s + k[(s ^ i) & 63]) ^ (s >> 3);
    }
    s ^= r;
  }
  printf("%016llx\n", (unsigned long long)s);
  return 0;
}
