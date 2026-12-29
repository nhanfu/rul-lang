// stats.h: time stamp counter ticks spent in the liveness fixed point, printed to stderr when the driver ends (-DFTL_LIVE_STATS).
#pragma once
#include <x86intrin.h>
#include <atomic>
#include <cstdio>

namespace RuxStats {

inline std::atomic<unsigned long> calls{0}, ticks{0}, inner{0}, cells{0}, blocks{0}, fallbacks{0};

// The driver ends with _exit, so patch.py makes it call this first.
inline void report() {
    std::fprintf(stderr, "live-stats calls=%lu ticks=%lu inner=%lu blocks=%lu cells=%lu fallbacks=%lu\n",
                 calls.load(), ticks.load(), inner.load(), blocks.load(), cells.load(), fallbacks.load());
}

struct Timer {
    unsigned long t0;
    Timer(std::size_t nb, std::size_t words) {
        ++calls, blocks += nb, cells += nb * words;
        t0 = __rdtsc();
    }
    ~Timer() { ticks += __rdtsc() - t0; }
};

}
