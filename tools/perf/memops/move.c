#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
typedef uint64_t u64; typedef uint8_t u8;
#define TRAP(c) do { if (__builtin_expect(c, 0)) exit(71); } while (0)
static u64 x[8], y[8]; static u64 *a = x, *b = y; static u64 na, nb;
int main(int argc, char **argv) {
  (void)argv;
  u64 s = (u64)(argc - 1);
  na = 8; a[0] = 5;
  for (u64 r = 0; r < 20000000; r++) {
    { u64 *t = a; a = b; b = t; nb = na; na = 0; } __asm__ volatile("" ::: "memory");
    TRAP((r & 7) >= nb); b[r & 7] = s;
    TRAP(((r + 1) & 7) >= nb); s = (s + b[(r + 1) & 7]) ^ (s >> 3);
    { u64 *t = a; a = b; b = t; na = nb; nb = 0; } __asm__ volatile("" ::: "memory");
    TRAP(0 >= na); s = s + a[0];
  }
  printf("%016llx\n", (unsigned long long)s);
  return 0;
}
