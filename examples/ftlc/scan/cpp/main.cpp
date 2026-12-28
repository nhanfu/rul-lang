// Runs FTLC's find_byte and count_byte (src/support/scan.h, unmodified) on the same text as ../scan.rux.
#include <algorithm>
#include <cstdio>
#include <string>
#include <cstdint>
namespace Ftl { using std::min; }
#include "support/scan.h"
static inline uint64_t next(uint64_t x) { x ^= x << 13; x ^= x >> 7; x ^= x << 17; return x; }

int main() {
    const size_t N = 4194304;
    std::string s(N, 0);
    uint64_t seed = 88172645463325252ull;
    for (size_t i = 0; i < N; ++i) {
        seed = next(seed);
        int c = 97 + ((seed >> 8) & 15), d = seed & 255;
        if (d < 3) c = 10;
        else if (d < 4) c = 34;
        else if (d < 5) c = 92;
        else if (d < 25) c = 32;
        s[i] = char(c);
    }
    uint64_t acc = 0;
    const char* b = s.data();
    const char* e = b + N;
    for (size_t r = 0; r < 40; ++r) {
        const char* at = b + r;
        while (at < e) {
            const char* q = Ftl::find_byte(at, e, '\n', '"', '\\');
            acc = acc * 31 + uint64_t(q - b);
            at = q + 1;
        }
        acc = acc * 31 + Ftl::count_byte(b + r, e, ' ');
    }
    std::printf("%020llu\n", (unsigned long long)(acc & 0x7fffffffffffffffull));
}
