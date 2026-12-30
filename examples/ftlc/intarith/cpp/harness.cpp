// Differential harness: runs FTLC's int_op (src/front/intarith.h, unmodified) over the same
// inputs as examples/ftlc/intarith/intarith.rux and prints the same hash. Build: compare.sh.
#include <cstdio>

#include "front/intarith.h"

using i64 = std::int64_t;
using u64 = std::uint64_t;

static i64 edge(i64 r, i64 sel) {
    switch (sel) {
        case 0: return 0;
        case 1: return 1;
        case 2: return -1;
        case 3: return INT64_MIN;
        case 4: return INT64_MAX;
        case 5: return 2147483647;
        case 6: return -2147483648LL;
        case 7: return 255;
        default: return r;
    }
}

// xorshift64, as in the Rux source
static i64 next(i64 s) {
    u64 x = u64(s);
    x = x ^ (x << 13);
    x = x ^ (x >> 7);
    x = x ^ (x << 17);
    return i64(x);
}

int main() {
    const int N_CASES = 1000000;
    const char ops[7] = {'+', '-', '*', '/', '%', 'l', 'r'};
    i64 seed = 88172645463325252LL;
    u64 h = 1469598103934665603ULL;
    for (int k = 0; k < N_CASES; ++k) {
        seed = next(seed);
        i64 ra = seed;
        seed = next(seed);
        i64 rb = seed;
        seed = next(seed);
        i64 rc = seed;
        int op = k % 7;
        i64 bits = 8 << ((u64(rc) >> 20) & 3);
        bool u = (u64(rc) >> 30) & 1;
        bool neg = (u64(rc) >> 31) & 1;
        i64 a = edge(ra, (u64(ra) >> 7) & 15);
        i64 b = edge(rb, (u64(rb) >> 7) & 15);
        Ftl::IntOp r = Ftl::int_op(ops[op], a, b, u, u32(bits), neg);
        h = (h ^ u64(r.v)) * 1099511628211ULL;
        h = (h ^ u64(r.ub ? 1 : 0)) * 1099511628211ULL;
    }
    u64 m = h & 9223372036854775807ULL;
    std::printf("%llu\n", static_cast<unsigned long long>(m));
    return 0;
}
