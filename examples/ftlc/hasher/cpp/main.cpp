// Runs FTLC's Ftl::hash128 (src/support/hash.h, unmodified) on the same strings as ../hasher.rux.
#include <cstdio>
#include <string>
#include <cstdint>
#include <algorithm>
namespace Ftl { using std::min; }
#include "support/hash.h"
static inline uint64_t next(uint64_t x) { x ^= x << 13; x ^= x >> 7; x ^= x << 17; return x; }

int main() {
    const size_t N = 1048576;
    std::string s(N, 0);
    uint64_t seed = 88172645463325252ull;
    for (size_t i = 0; i < N; ++i) seed = next(seed), s[i] = char(seed & 255);
    uint64_t acc = 0;
    for (size_t r = 0; r < 60; ++r) {
        size_t at = 0, k = r;
        while (at < N) {
            size_t n = 1 + ((unsigned char)s[at] + k) % 48;
            if (N - at < n) n = N - at;
            Ftl::Hash128 h = Ftl::hash128(std::string_view(s.data() + at, n));
            acc = (acc ^ h.lo ^ (h.hi << 1 | h.hi >> 63)) * 1099511628211ull;
            at += n, ++k;
        }
    }
    std::printf("%020llu\n", (unsigned long long)(acc & 0x7fffffffffffffffull));
}
