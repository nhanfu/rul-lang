#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
typedef uint64_t u64; typedef uint8_t u8;
#define TRAP(c) do { if (__builtin_expect(c, 0)) exit(71); } while (0)
static u8 a[4096];
static inline u64 le32(const u8 *p) { uint32_t v; memcpy(&v, p, 4); return v; }
static inline u64 le64(const u8 *p) { u64 v; memcpy(&v, p, 8); return v; }
int main(int argc, char **argv) {
  (void)argv;
  u64 s = (u64)(argc - 1);
  for (u64 k = 0; k < 4096; k++) a[k] = (u8)(k * 31 + 7);
  for (u64 r = 0; r < 30000; r++) {
    for (u64 i = 0; i < 4096; i += 4) {
      s = (s + __builtin_bswap32(le32(a + i))) ^ (s >> 3);
    }
    s ^= r;
  }
  printf("%016llx\n", (unsigned long long)s);
  return 0;
}
