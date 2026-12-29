#include <stdint.h>
#include <string.h>
#include <unistd.h>
typedef uint64_t u64; typedef uint8_t u8;
static const u64 n = 512;
int main(int argc, char **argv) {
  (void)argv;
  u64 s = (u64)(argc - 1);
  for (u64 r = 0; r < 3000; r++) {
    for (u64 i = 0; i < 10000; i++) {
      s = (s + *(volatile const u64 *)&n) ^ (s >> 3);
    }
  }
  return write(1, &s, 8) != 8;
}
