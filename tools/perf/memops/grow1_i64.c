#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
typedef uint64_t u64; typedef uint8_t u8;
#define TRAP(c) do { if (__builtin_expect(c, 0)) exit(71); } while (0)
static u64 a[4096]; static u64 n;
static inline void grow(u64 d) { TRAP((long long)d < 0); u64 m = n + d; TRAP(m > 4096); for (u64 j = n; j < m; j++) a[j] = 0; n = m; }
int main(int argc, char **argv) {
  (void)argv;
  u64 s = (u64)(argc - 1);
  for (u64 r = 0; r < 3000; r++) {
    n = 0;
    for (u64 i = 0; i < 4096; i++) { grow(1); TRAP(i >= n); a[i] = (u64)i; __asm__ volatile("" ::: "memory"); }
    s = s + n + a[r & 4095];
  }
  printf("%016llx\n", (unsigned long long)s);
  return 0;
}
