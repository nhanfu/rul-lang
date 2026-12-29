#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
typedef uint64_t u64; typedef uint8_t u8;
#define TRAP(c) do { if (__builtin_expect(c, 0)) exit(71); } while (0)
static u64 a[4096]; static u64 n;
static inline u64 push(u64 v) { u64 i = n; TRAP(i + 1 > 4096); a[i] = 0; n = i + 1; a[i] = v; return i; }
int main(int argc, char **argv) {
  (void)argv;
  u64 s = (u64)(argc - 1);
  for (u64 r = 0; r < 3000; r++) {
    n = 0;
    for (u64 i = 0; i < 4096; i++) { s = s + push(i); __asm__ volatile("" ::: "memory"); }
  }
  printf("%016llx\n", (unsigned long long)s);
  return 0;
}
