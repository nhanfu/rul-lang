#include <stdint.h>
#include <string.h>
#include <unistd.h>
typedef uint64_t u64; typedef uint8_t u8;
static const u64 k[64] = {1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 40, 41, 42, 43, 44, 45, 46, 47, 48, 49, 50, 51, 52, 53, 54, 55, 56, 57, 58, 59, 60, 61, 62, 63, 64};
int main(int argc, char **argv) {
  (void)argv;
  u64 s = (u64)(argc - 1);
  for (u64 r = 0; r < 3000; r++) {
    for (u64 i = 0; i < 10000; i++) {
      s = (s + k[(s ^ i) & 63]) ^ (s >> 3);
    }
  }
  return write(1, &s, 8) != 8;
}
