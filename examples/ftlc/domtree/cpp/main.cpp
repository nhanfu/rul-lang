// Contains code copied from FTLC (https://github.com/rysana-os/ftlc), MIT License, Copyright (c) 2026 Rysana, Inc.
// The CFG analyses of FTLC src/ir/cfg.cpp: compute_rpo_now, compute_dominators_now, number_dominators and
// compute_loop_depth_now (with loop_body). They are copied onto flat arrays, because FTLC's version takes its
// own Function, Block and Inst types: a Block* is a block index here (64 bit, -1 for null) and each field of
// Block is an array with the width it has there. Verification, epochs and profile data are left out.
// Same graphs as ../domtree.rux.
#include <cstdio>
#include <cstdint>
#include <cstring>
#include <utility>
using i32 = int32_t; using i64 = int64_t; using u8 = uint8_t; using u32 = uint32_t; using u64 = uint64_t;
static inline u64 next(u64 x) { x ^= x << 13; x ^= x >> 7; x ^= x << 17; return x; }

static const i64 NF = 128, NP = 65536, NE = 131072, MAXB = 512, ROUNDS = 40;
// Function: blocks (from fat), number of blocks
static i64 fat[NF], fnb[NF], blocks[NP];
// Block
static i64 succ[NE], idom[NP], pred_at[NP];
static u32 nsucc[NP], npred[NP], last_kid[NP];
static i32 id[NP], rpo[NP], dom_pre[NP], dom_post[NP], depth[NP];
static i64 pred[NE];
// DomKid, and the scratch vectors
static struct { i64 b; u32 next; } kids[MAXB];
static i64 order[MAXB], work[NE], latches[MAXB], body[MAXB];
static struct { i64 b; u64 k; } stack[MAXB];
static u8 state[MAXB], mark[MAXB];
static u32 walked[MAXB];
static u8 gen = 0;

static void remove_pred(i64 b, i64 p) {
    i64* v = pred + pred_at[b];
    for (u32 k = 0; k < npred[b]; ++k)
        if (v[k] == p) {
            for (u32 j = k + 1; j < npred[b]; ++j) v[j - 1] = v[j];
            --npred[b];
            return;
        }
}

static void compute_rpo(i64 f) {
    i64* fb = blocks + fat[f];
    i64 nb = fnb[f];
    for (i64 i = 0; i < nb; ++i) id[fb[i]] = i32(i);
    if (++gen == 0) std::memset(state, 0, sizeof state), gen = 1;
    const u8 g = gen;
    i64 top = 0, out = nb;
    stack[0] = {fb[0], 0};
    state[0] = g;
    for (;;) {
        i64 b = stack[top].b;
        u64 k = stack[top].k;
        if (k < nsucc[b]) {
            i64 s = succ[b * 2 + k];
            stack[top].k = k + 1;
            if (state[id[s]] != g) {
                state[id[s]] = g;
                stack[++top] = {s, 0};
            }
        } else {
            order[--out] = b;
            if (top == 0) break;
            --top;
        }
    }
    if (out != 0)
        for (i64 i = 0; i < nb; ++i) {
            i64 b = fb[i];
            if (state[id[b]] != g) {
                rpo[b] = -1;
                for (u32 k = 0; k < nsucc[b]; ++k) remove_pred(succ[b * 2 + k], b);
            }
        }
    nb -= out;
    fnb[f] = nb;
    for (i64 i = 0; i < nb; ++i) {
        i64 b = order[out + i];
        fb[i] = b;
        id[b] = i32(i);
        rpo[b] = i32(i);
    }
}

static inline i64 common_dominator(i64 a, i64 b) {
    while (a != b) {
        while (rpo[a] > rpo[b]) a = idom[a];
        while (rpo[b] > rpo[a]) b = idom[b];
    }
    return a;
}

static bool dominates(i64 a, i64 b) {
    while (b != a) {
        if (idom[b] == b || idom[b] < 0) return false;
        b = idom[b];
    }
    return true;
}

static void compute_dominators(i64 f) {
    const i64* fb = blocks + fat[f];
    i64 nb = fnb[f];
    bool settled = true;
    for (i64 i = 0; i < nb; ++i) {
        i64 b = fb[i];
        idom[b] = -1;
        last_kid[b] = 0;
        settled &= rpo[b] == i32(i);
    }
    idom[fb[0]] = fb[0];
    bool retreating = false, have_walked = false;
    for (i64 i = 1; i < nb; ++i) {
        i64 b = fb[i], nd = -1;
        for (const i64 *q = pred + pred_at[b], *e = q + npred[b]; q != e; ++q) {
            i64 p = *q;
            if (idom[p] < 0) {
                retreating = true;
                continue;
            }
            if (nd >= 0 && settled && npred[b] > 8) {
                if (!have_walked) std::memset(walked, 0, size_t(nb) * sizeof(u32)), have_walked = true;
                while (rpo[p] > rpo[nd] && std::exchange(walked[rpo[p]], u32(i)) != u32(i)) p = idom[p];
                if (rpo[p] > rpo[nd]) continue;
            }
            nd = nd >= 0 ? common_dominator(p, nd) : p;
        }
        idom[b] = nd;
    }
    if (retreating && settled)
        for (i64 i = 1; i < nb && settled; ++i) {
            i64 b = fb[i];
            for (const i64 *q = pred + pred_at[b], *e = q + npred[b]; q != e; ++q)
                if (rpo[*q] >= rpo[b] && !dominates(b, *q)) {
                    settled = false;
                    break;
                }
        }
    for (bool changed = !settled; changed;) {
        changed = false;
        for (i64 i = 1; i < nb; ++i) {
            i64 b = fb[i], nd = -1;
            for (const i64 *q = pred + pred_at[b], *e = q + npred[b]; q != e; ++q) {
                if (idom[*q] < 0) continue;
                nd = nd >= 0 ? common_dominator(*q, nd) : *q;
            }
            if (nd != idom[b]) {
                idom[b] = nd;
                changed = true;
            }
        }
    }
    for (u32 i = 1; i < nb; ++i) {
        u32& last = last_kid[idom[fb[i]]];
        kids[i] = {fb[i], last ? std::exchange(kids[last].next, i) : i};
        last = i;
    }
}

static void number_dominators(i64 f) {
    const i64* fb = blocks + fat[f];
    for (i64 i = 0; i < fnb[f]; ++i) dom_pre[fb[i]] = dom_post[fb[i]] = -1;
    i32 t = 0;
    i64 top = 0;
    dom_pre[fb[0]] = t++;
    stack[0] = {fb[0], 0};
    while (top >= 0) {
        i64 x = stack[top].b;
        u64 at = stack[top].k;
        if (at != last_kid[x]) {
            at = kids[at ? at : last_kid[x]].next;
            stack[top].k = at;
            i64 c = kids[at].b;
            dom_pre[c] = t++;
            stack[++top] = {c, 0};
        } else {
            dom_post[x] = t++;
            --top;
        }
    }
}

static inline bool dom_holds(i64 a, i64 b) {
    return dom_pre[a] >= 0 && dom_pre[b] >= dom_pre[a] && dom_post[b] <= dom_post[a];
}

static i64 loop_body(i64 h, i64 nl) {
    i64 n = 1, w = 0;
    body[0] = h;
    mark[id[h]] = 1;
    for (; w < nl; ++w) work[w] = latches[w];
    while (w != 0) {
        i64 x = work[--w];
        if (mark[id[x]]) continue;
        mark[id[x]] = 1;
        body[n++] = x;
        for (const i64 *q = pred + pred_at[x], *e = q + npred[x]; q != e; ++q)
            if (!mark[id[*q]]) work[w++] = *q;
    }
    return n;
}

static void compute_loop_depth(i64 f) {
    const i64* fb = blocks + fat[f];
    i64 nb = fnb[f], first = nb;
    for (i64 i = 0; i < nb; ++i) depth[fb[i]] = 0;
    for (i64 i = 0; i < nb && first == nb; ++i)
        for (const i64 *q = pred + pred_at[fb[i]], *e = q + npred[fb[i]]; q != e; ++q)
            if (rpo[*q] >= rpo[fb[i]]) {
                first = i;
                break;
            }
    if (first == nb) return;
    number_dominators(f);
    std::memset(mark, 0, size_t(nb));
    for (i64 i = first; i < nb; ++i) {
        i64 h = fb[i], nl = 0;
        for (const i64 *q = pred + pred_at[h], *e = q + npred[h]; q != e; ++q)
            if (rpo[*q] >= rpo[h] && dom_holds(h, *q)) latches[nl++] = *q;
        if (nl == 0) continue;
        i64 n = loop_body(h, nl);
        for (i64 j = 0; j < n; ++j) {
            i64 x = body[j];
            if (depth[x] < 32767) ++depth[x];
            mark[id[x]] = 0;
        }
    }
}

static void add_edge(i64 b, i64 to) {
    succ[b * 2 + nsucc[b]++] = to;
    ++npred[to];
}

static void make_graphs() {
    u64 seed = 88172645463325252ull;
    i64 at = 0;
    for (i64 f = 0; f < NF; ++f) {
        seed = next(seed);
        i64 nb = 16 + i64((seed >> 8) & 255) + i64((seed >> 20) & 127), last = at + nb - 1;
        fat[f] = at;
        fnb[f] = nb;
        for (i64 b = at; b < last; ++b) {
            blocks[b] = b;
            seed = next(seed);
            i64 kind = seed & 31, r = (seed >> 8) & 127, to = -1;
            if (kind < 10) to = b + 2 + (r & 15);
            if (10 <= kind && kind < 14) to = b - (r & 15);
            if (kind == 14 || kind == 15) to = last;
            if (kind == 17) to = b + 2 + (r & 3);
            if (kind == 18) to = b - r;
            if (kind != 16 && !(kind == 17 && to <= last)) add_edge(b, b + 1);
            if (to >= at && to <= last && to != b + 1) add_edge(b, to);
        }
        blocks[last] = last;
        at += nb;
    }
    i64 sum = 0;
    for (i64 b = 0; b < at; ++b) {
        pred_at[b] = sum;
        sum += npred[b];
        npred[b] = 0;
    }
    for (i64 b = 0; b < at; ++b)
        for (u32 k = 0; k < nsucc[b]; ++k) {
            i64 s = succ[b * 2 + k];
            pred[pred_at[s] + npred[s]++] = b;
        }
}

int main() {
    make_graphs();
    u64 h = 0;
    for (i64 r = 0; r < ROUNDS; ++r)
        for (i64 f = 0; f < NF; ++f) {
            compute_rpo(f);
            compute_dominators(f);
            compute_loop_depth(f);
            const i64* fb = blocks + fat[f];
            for (i64 i = 0; i < fnb[f]; ++i) {
                i64 b = fb[i];
                h = (h ^ u64(b + rpo[idom[b]] * 65536 + i64(depth[b]) * 4294967296)) * 1099511628211ull;
            }
        }
    std::printf("%020llu\n", (unsigned long long)(h & 0x7fffffffffffffffull));
}
