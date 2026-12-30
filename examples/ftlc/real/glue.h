// glue.h: the host side of liveness.rux inside FTLC.
//
// FTLC links only static programs and refuses shared libraries, so the library that `ruxc --shared` writes is
// compiled into the program as bytes (liveness_so.h, made by embed.py) and loaded here: one PT_LOAD segment,
// mapped read, write and execute, and one R_X86_64_TPOFF64 relocation for the library's per-thread word.
#pragma once
#include <sys/mman.h>
#include "liveness_so.h"
#ifdef FTL_LIVE_STATS
#include "stats.h"
#endif

struct RuxResult {
    int status;
    long value;
};
// FTLC 0.5.0 deletes a call through a pointer that returns a struct when no function of the program can be the
// target, as is the case for code loaded at run time (the program then runs on as if the call had returned zeros).
// So the call is a jump written in assembly, which the compiler cannot see through.
extern "C" {
void* rl_target;  // defined here: FTLC is built as one unit
RuxResult rl_jump(const void*, long, const void*, long, void*, long);
}
asm(".text\n.p2align 4\n.globl rl_jump\nrl_jump:\n\tjmpq *rl_target(%rip)\n");

namespace RuxLiveness {

using Result = RuxResult;

using Fn = Result (*)(const void*, long, const void*, long, void*, long);

// The library keeps the address of its per-thread runtime block in this word.
inline thread_local unsigned long tls_word = 0;

inline unsigned long le(const unsigned char* p, int n) {
    unsigned long v = 0;
    while (n--) v = v << 8 | p[n];
    return v;
}

inline Fn load() {
    const unsigned char* so = rl_so;
    const unsigned char* ph = so + le(so + 32, 8);
    unsigned long nph = le(so + 56, 2), filesz = 0, memsz = 0, dyn = 0;
    for (unsigned long i = 0; i < nph; ++i, ph += 56) {
        if (le(ph, 4) == 1) filesz = le(ph + 32, 8), memsz = le(ph + 40, 8);
        if (le(ph, 4) == 2) dyn = le(ph + 16, 8);
    }
    void* m = mmap(nullptr, memsz, PROT_READ | PROT_WRITE | PROT_EXEC, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (m == MAP_FAILED || !dyn) return nullptr;
    unsigned char* base = static_cast<unsigned char*>(m);
    std::memcpy(base, so, filesz);
    unsigned long rela = 0, relasz = 0, sym = 0, str = 0, hash = 0;
    for (const unsigned char* d = base + dyn; le(d, 8); d += 16) {
        unsigned long tag = le(d, 8), v = le(d + 8, 8);
        if (tag == 7) rela = v;
        if (tag == 8) relasz = v;
        if (tag == 6) sym = v;
        if (tag == 5) str = v;
        if (tag == 4) hash = v;
    }
    for (unsigned long r = 0; r < relasz; r += 24) {
        const unsigned char* e = base + rela + r;
        if (le(e + 8, 4) != 18) return nullptr;  // only R_X86_64_TPOFF64 is expected
        char* tp = static_cast<char*>(__builtin_thread_pointer());
        long off = reinterpret_cast<char*>(&tls_word) - tp + long(le(e + 16, 8));
        std::memcpy(base + le(e, 8), &off, 8);
    }
    unsigned long nsym = le(base + hash + 4, 4);
    for (unsigned long i = 1; i < nsym; ++i) {
        const unsigned char* s = base + sym + i * 24;
        if (std::strcmp(reinterpret_cast<const char*>(base + str + le(s, 4)), "rl_liveness") == 0)
            return reinterpret_cast<Fn>(base + le(s + 8, 8));
    }
    return nullptr;
}

// The arrays of one thread, kept for the next call. They grow and are not set to zero: every cell the library reads
// is written first.
template <class T> struct Buffer {
    T* p = nullptr;
    std::size_t cap = 0;
    T* room(std::size_t n) {
        if (n > cap) {
            std::free(p);
            cap = n + n / 2 + 64;
            p = static_cast<T*>(std::malloc(cap * sizeof(T)));
            if (!p) cap = 0;
        }
        return p;
    }
    ~Buffer() { std::free(p); }
};

// The fixed point over the rows of use and def. false: the sizes are above what the library takes, or it could not
// run; live_in and live_out are then unchanged and the caller runs its own loop.
template <class Function, class Vec64>
inline bool solve(const Function& f, std::size_t nb, std::size_t words, const Vec64& use, const Vec64& def,
                  Vec64& live_in, Vec64& live_out) {
    static const bool loaded = (rl_target = reinterpret_cast<void*>(load())) != nullptr;
    std::size_t cells = nb * words;
    if (!loaded || nb > 1000000 || cells > 524288) return false;
    // gr is written in one pass over the blocks (liveness.rux states the layout). Its edges are not counted before
    // the pass, so the room asked for is a guess and the pass stops to ask for more.
    thread_local Buffer<long> graph;
    thread_local Buffer<unsigned long> set_cells, io_cells;
    std::size_t head = 3 + 2 * nb, at = head;
    long* gr = graph.room(head + 8 * nb);
    if (!gr) return false;
    std::size_t cap = graph.cap;
    gr[0] = long(nb), gr[1] = long(words);
    auto* const* blocks = f.blocks.data();
    for (std::size_t b = 0; b < nb; ++b) {
        const auto* block = blocks[b];
        auto* const* s = block->succs.data();
        auto* const* p = block->preds.data();
        std::size_t ns = block->succs.size(), np = block->preds.size();
        if (at + ns + np > cap) [[unlikely]] {
            std::size_t more = 2 * (at + ns + np);
            if (more > 4194304) return false;
            long* bigger = static_cast<long*>(std::realloc(graph.p, more * sizeof(long)));
            if (!bigger) return false;
            graph.p = gr = bigger, graph.cap = cap = more;
        }
        gr[2 + 2 * b] = long(at);
        for (std::size_t k = 0; k < ns; ++k) gr[at++] = long(s[k]->id);
        gr[3 + 2 * b] = long(at);
        for (std::size_t k = 0; k < np; ++k) gr[at++] = long(p[k]->id);
    }
    gr[2 + 2 * nb] = long(at);
    if (at > 4194304) return false;
    unsigned long* sets = set_cells.room(2 * cells);
    unsigned long* io = io_cells.room(2 * cells);
    if (!sets || !io) return false;
    std::memcpy(sets, use.data(), cells * 8);
    std::memcpy(sets + cells, def.data(), cells * 8);
    // io[0, cells) is for live_in, which the library only writes.
    std::memcpy(io + cells, live_out.data(), cells * 8);
#ifdef FTL_LIVE_STATS
    unsigned long t0 = __rdtsc();
#endif
    Result r = rl_jump(gr, long(at * 8), sets, long(2 * cells * 8), io, long(2 * cells * 8));
#ifdef FTL_LIVE_STATS
    RuxStats::inner += __rdtsc() - t0;
#endif
    if (r.status != 0) return false;
    std::memcpy(live_in.data(), io, cells * 8);
    std::memcpy(live_out.data(), io + cells, cells * 8);
    return true;
}

}
