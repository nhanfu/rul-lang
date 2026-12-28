// Contains code copied from FTLC (https://github.com/rysana-os/ftlc), MIT License, Copyright (c) 2026 Rysana, Inc.
// The fixpoint loop of FTLC src/backend/liveness.h (solve_liveness), copied onto flat arrays: FTLC's version
// takes its own IR types. Same graph and bit sets as ../liveness.rux.
#include <cstdio>
#include <cstdint>
#include <vector>
using u64 = uint64_t;
static inline uint64_t next(uint64_t x) { x ^= x << 13; x ^= x >> 7; x ^= x << 17; return x; }

static const size_t NB = 4000, words = 32;
int main() {
    std::vector<u64> live_in(NB * words), live_out(NB * words), use(NB * words), def(NB * words);
    std::vector<int64_t> succ(NB * 2, -1), pred_at(NB + 1, 0), pred(NB * 2), seen(NB, 0);
    u64 seed = 88172645463325252ull;
    for (size_t b = 0; b < NB; ++b) {
        for (size_t j = 0; j < words; ++j) {
            seed = next(seed); u64 x = seed;
            seed = next(seed); u64 y = seed;
            seed = next(seed); use[b * words + j] = x & y & seed;
            seed = next(seed); u64 z = seed;
            seed = next(seed); def[b * words + j] = z & seed;
        }
        seed = next(seed);
        if (b + 1 < NB) succ[b * 2] = int64_t(b + 1);
        u64 kind = seed & 15;
        if (kind < 4) { size_t far = b + 2 + ((seed >> 8) & 63); if (far < NB) succ[b * 2 + 1] = int64_t(far); }
        if (kind == 4) { int64_t back = int64_t(b) - int64_t((seed >> 8) & 31); if (back >= 0) succ[b * 2 + 1] = back; }
    }
    for (size_t i = 0; i < NB * 2; ++i) if (succ[i] >= 0) pred_at[succ[i] + 1]++;
    for (size_t i = 0; i < NB; ++i) pred_at[i + 1] += pred_at[i];
    for (size_t i = 0; i < NB * 2; ++i) if (succ[i] >= 0) pred[pred_at[succ[i]] + seen[succ[i]]++] = int64_t(i / 2);
    u64 acc = 0;
    for (u64 r = 0; r < 30; ++r) {
        use[(r * 131) % (NB * words)] ^= u64(1) << (r & 63);
        std::fill(live_in.begin(), live_in.end(), 0);
        std::fill(live_out.begin(), live_out.end(), 0);
        std::vector<uint32_t> work(NB);
        for (size_t bi = 0; bi < NB; ++bi) work[bi] = uint32_t(bi);
        std::vector<uint8_t> queued(NB, 1);
        u64 visits = 0;
        while (!work.empty()) {
            size_t bi = work.back();
            work.pop_back();
            queued[bi] = 0;
            ++visits;
            u64* out = live_out.data() + bi * words;
            for (int k = 0; k < 2; ++k) {
                int64_t x = succ[bi * 2 + k];
                if (x < 0) continue;
                const u64* in = live_in.data() + x * words;
                for (size_t w = 0; w < words; ++w) out[w] |= in[w];
            }
            u64* in = live_in.data() + bi * words;
            bool grew = false;
            for (size_t w = 0; w < words; ++w) {
                u64 nv = use[bi * words + w] | (out[w] & ~def[bi * words + w]);
                if (nv != in[w]) in[w] = nv, grew = true;
            }
            if (grew)
                for (int64_t q = pred_at[bi]; q < pred_at[bi + 1]; ++q) {
                    size_t p = pred[q];
                    if (!queued[p]) queued[p] = 1, work.push_back(uint32_t(p));
                }
        }
        u64 h = visits;
        for (u64 x : live_in) h = (h ^ x) * 1099511628211ull;
        acc ^= h;
    }
    std::printf("%020llu\n", (unsigned long long)(acc & 0x7fffffffffffffffull));
}
