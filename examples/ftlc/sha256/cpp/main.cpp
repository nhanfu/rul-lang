// Runs FTLC's Ftl::sha256 (src/support/sha256.h, unmodified) on the same input as ../sha256.rux.
#include <cstdio>
#include <string>
#include <cstdint>
#include "support/sha256.h"
static inline uint64_t next(uint64_t x) { x ^= x << 13; x ^= x >> 7; x ^= x << 17; return x; }

int main() {
    const size_t N = 16777216;
    std::string s(N, 0);
    uint64_t seed = 88172645463325252ull;
    for (size_t i = 0; i < N; ++i) seed = next(seed), s[i] = char(seed & 255);
    uint64_t acc = 0;
    for (size_t r = 0; r < 4; ++r) {
        auto d = Ftl::sha256(std::string_view(s.data(), N - r));
        uint64_t top = 0;
        for (int k = 0; k < 8; ++k) top = top << 8 | d[k];
        acc ^= top;
        s[r] = char(d[31]);
    }
    std::printf("%020llu\n", (unsigned long long)(acc & 0x7fffffffffffffffull));
}
