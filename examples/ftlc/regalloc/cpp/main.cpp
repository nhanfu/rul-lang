// Uses code of FTLC (https://github.com/rysana-os/ftlc), MIT License, Copyright (c) 2026 Rysana, Inc.
// Driver for FTLC src/backend/regalloc.cpp (local_scan), included as it is. The intervals, clobbers and
// fixed points are made here, the same as in ../regalloc.rux.
#include "backend/regalloc.cpp"
#include <cstdio>
using namespace Ftl;
using namespace Ftl::Backend;

static u64 seed = 88172645463325252ull;
static u64 rnd() { return seed ^= seed << 13, seed ^= seed >> 7, seed ^= seed << 17; }

static constexpr int NF = 64, ROUNDS = 50;
struct Func {
    Vec<LiveInterval> ivs;
    Vec<i32> clobbers;
    Vec<FixedPoint> fixed;
};

static void make(Func& fn, int f) {
    i32 n = i32(128 + (rnd() & 255));
    i32 end = 2 * n + 64;
    for (i32 p = i32(rnd() & 31); p < end; p += i32(20 + (rnd() & 31))) fn.clobbers.push_back(p);
    for (i32 p = i32(rnd() & 15); p < end;) {
        u64 x = rnd();
        FixedPoint q;
        q.pos = p;
        q.exempt = (x & 3) == 0 ? p / 2 : -1;
        q.regs = (x >> 2 & 1) ? 2 : 5;
        q.exempt_regs = 1;
        fn.fixed.push_back(q);
        p += i32(8 + (x >> 8 & 31));
    }
    fn.ivs.resize(n);
    for (i32 v = 0; v < n; ++v) {
        LiveInterval& iv = fn.ivs[v];
        u64 x = rnd(), y = rnd(), z = rnd();
        i32 from = 2 * v + (f % 4 == 3 ? i32(x & 15) : 0);
        i32 kind = i32(x >> 8 & 15);
        i32 len = 2 + i32(x >> 16 & (kind < 10 ? 15 : kind < 14 ? 63 : 255));
        bool fl = (x >> 28 & 3) == 0;
        iv.allowed = (y & 31) == 0 ? 0 : fl ? 0xFFFF0000u : 0xFFEFu;
        if ((y >> 5 & 15) == 0) {
            i32 k = 2 + i32(y >> 9 & 3), gap = 1 + i32(y >> 12 & 15), part = len / k + 1;
            for (i32 j = 0; j < k; ++j) iv.ranges.push_back({from + j * (part + gap), from + j * (part + gap) + part});
        } else {
            iv.ranges.push_back({from, from + len});
        }
        auto back = [&](u64 d) { return max(v - 1 - i32(d), -1); };
        if (y >> 20 & 1) iv.hints[0] = back(y >> 21 & 7);
        if (iv.hints[0] >= 0 && (y >> 24 & 3) == 0) iv.hints[1] = back(y >> 26 & 31);
        if ((y >> 32 & 7) == 0) iv.fixed_hint = i8((fl ? 16 : 0) + i32(y >> 35 & 15));
        iv.fixed_first = (y >> 39 & 3) == 0;
        if ((y >> 41 & 7) == 0) iv.avoid = back(y >> 44 & 15);
        if ((y >> 48 & 15) == 0) iv.avoid2 = back(y >> 52 & 7);
        iv.avoid_soft = y >> 55 & 1;
        if ((y >> 56 & 15) == 0) iv.alias = back(y >> 60 & 7);
        iv.weight = f32(i64((1 + (z & 1023)) << (z >> 10 & 3) * 3));
    }
}

int main() {
    RegisterFile rf;
    rf.all = {0, 1, 2, 6, 7, 8, 9, 10, 11, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 3, 5, 12, 13, 14, 15};
    rf.all_mask = 0xFFFFFFEFu;
    rf.caller_saved = 0xFFFF0FC7u;
    Vec<Func> fns(NF);
    for (int f = 0; f < NF; ++f) make(fns[f], f);
    u64 h = 0;
    Vec<i32> loc;
    for (int r = 0; r < ROUNDS; ++r)
        for (Func& fn : fns) {
            fn.ivs[r * 5 % fn.ivs.size()].weight = f32(1 + r * 37 % 1000);
            RegAllocConfig cfg(rf);
            cfg.clobbers = &fn.clobbers;
            cfg.fixed_points = &fn.fixed;
            loc.assign(fn.ivs.size(), no_loc);
            i32 slots = local_scan(fn.ivs, cfg, loc);
            h = (h ^ u64(i64(slots))) * 1099511628211ull;
            for (i32 l : loc) h = (h ^ u64(i64(l))) * 1099511628211ull;
        }
    std::printf("%020llu\n", (unsigned long long)(h & 0x7fffffffffffffffull));
}
