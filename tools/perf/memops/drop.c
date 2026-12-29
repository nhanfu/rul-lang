#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
typedef uint64_t u64; typedef uint8_t u8;
#define TRAP(c) do { if (__builtin_expect(c, 0)) exit(71); } while (0)
static u64 a[1]; static u64 n;
int main(int argc, char **argv) {
  (void)argv;
  u64 s = (u64)(argc - 1);
  for (u64 r = 0; r < 20000000; r++) {
    n = 0; __asm__ volatile("" ::: "memory");
    n = 1; a[0] = 0; __asm__ volatile("" ::: "memory");
    a[0] = a[0] + r;
    s = (s + a[0]) ^ (s >> 3);
  }
  printf("%016llx\n", (unsigned long long)s);
  return 0;
}
