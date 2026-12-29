// Contains code copied from FTLC (https://github.com/rysana-os/ftlc), MIT License, Copyright (c) 2026 Rysana, Inc.
// The core of FTLC src/ir/lvn.cpp (local_value_numbering): VKey, VKeyHash, ScopedValueTable, the slot table of
// canonicalize_constants, the default case and the unknown-class part of Load and Store, the walk over the
// dominator tree with rollback, and Replacer of src/ir/util.h with fold_int_binary for constant operands.
// FTLC's version takes its own Function, AliasInfo and dominator tree, so the code is copied here onto flat
// arrays: an instruction is 24 bytes and is named by its index, not a pointer. Op, Ty and the predicates on Op
// come from FTLC's own ir/ir.h. Same input and steps as ../lvn.rux.
#include <cstdio>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <vector>
#include "ir/ir.h"
using namespace Ftl;
using namespace Ftl::IR;

static inline uint64_t next(uint64_t x) { x ^= x << 13; x ^= x >> 7; x ^= x << 17; return x; }

static const int NF = 32, NI = 1024, BI = 40, NB = 26, ROUNDS = 100;  // functions, ids, per block, blocks

enum : u8 { DEAD = 1, NSW = 2, INT_ADDR = 4 };
struct Ins {
    i64 imm;
    i32 a, b, c;  // operand ids, 0 none
    Op op;
    Ty ty;
    u8 nops, flags;
};
static_assert(sizeof(Ins) == 24);

struct VKey {
    i64 imm;
    i32 a, b, c;
    Op op;
    Ty ty;
    bool operator==(const VKey& o) const {
        return op == o.op && ty == o.ty && imm == o.imm && a == o.a && b == o.b && c == o.c;
    }
};
struct VKeyHash {
    [[gnu::always_inline]] usize operator()(const VKey& k) const {
        u64 h = u64(k.op) * 0x9E3779B97F4A7C15ull ^ u64(k.ty) << 8;
        h ^= u64(k.imm) * 0xC2B2AE3D27D4EB4Full;
        h ^= (u64(u32(k.a)) << 1) * 0x165667B19E3779F9ull;
        h ^= (u64(u32(k.b)) << 2) * 0x27D4EB2F165667C5ull;
        h ^= u64(u32(k.c)) * 0x94D049BB133111EBull;
        return usize(h ^ (h >> 31));
    }
};

// one table for all functions, as the thread_local spare of FTLC gives
struct ScopedValueTable {
    std::vector<VKey> keys_;
    std::vector<i64> vals_;
    std::vector<i64> log_;
    usize mask_ = 0;
    void open(usize expected) {
        usize cap = 16;
        while (cap < expected * 2) cap <<= 1;
        if (vals_.size() < cap) keys_.resize(cap), vals_.assign(cap, 0), log_.reserve(cap / 2);
        mask_ = vals_.size() - 1;
    }
    [[gnu::always_inline]] i64 find_slot(const VKey& k, usize& slot) const {
        const VKey* keys = keys_.data();
        const i64* vals = vals_.data();
        for (usize s = VKeyHash{}(k)&mask_;; s = (s + 1) & mask_) {
            if (!vals[s]) {
                slot = s;
                return 0;
            }
            if (keys[s] == k) return vals[s];
        }
    }
    [[gnu::always_inline]] void insert_at(usize s, const VKey& k, i64 v) {
        if (log_.size() * 2 + 2 > mask_ + 1) return;
        keys_[s] = k;
        vals_[s] = v;
        log_.push_back(i64(s));
    }
    [[gnu::always_inline]] i64 find_or_insert(const VKey& k, i64 v) {
        usize slot;
        i64 hit = find_slot(k, slot);
        if (!hit) insert_at(slot, k, v);
        return hit;
    }
    void rollback(usize m) {
        while (log_.size() > m) {
            vals_[log_.back()] = 0;
            log_.pop_back();
        }
    }
};

struct Slot {
    u64 bits;
    i64 first;
    u32 stamp, kind;
};
struct ConstTable {
    Slot* slots = nullptr;
    usize cap = 0, used = 0;
    u32 stamp = 0;
    static usize slot_of(const Slot* slots, usize mask, u32 stamp, u64 bits, u32 kind) {
        u64 h = (bits ^ bits >> 32 ^ u64(kind) << 52) * 0x9E3779B97F4A7C15ull;
        usize s = usize(h ^ h >> 29) & mask;
        while (slots[s].stamp == stamp && (slots[s].bits != bits || slots[s].kind != kind)) s = (s + 1) & mask;
        return s;
    }
    void open() {
        if (!cap) cap = 256, slots = static_cast<Slot*>(std::calloc(cap, sizeof(Slot)));
        ++stamp, used = 0;
    }
    // the instruction that holds this constant already, or 0 after i was entered
    i64 enter(u64 bits, u32 kind, i64 i) {
        usize s = slot_of(slots, cap - 1, stamp, bits, kind);
        if (slots[s].stamp == stamp) return slots[s].first;
        slots[s] = {bits, i, stamp, kind};
        if (++used * 2 > cap) {
            Slot* old = slots;
            usize n = cap;
            cap *= 2;
            slots = static_cast<Slot*>(std::calloc(cap, sizeof(Slot)));
            for (usize k = 0; k < n; ++k)
                if (old[k].stamp == stamp) slots[slot_of(slots, cap - 1, stamp, old[k].bits, old[k].kind)] = old[k];
            std::free(old);
        }
        return 0;
    }
};

static Op mirrored(Op op) {
    static constexpr Op mirror[] = {Op::Eq, Op::Ne, Op::Sgt, Op::Sge, Op::Slt, Op::Sle, Op::Ugt, Op::Uge, Op::Ult,
                                    Op::Ule};
    return mirror[int(op) - int(Op::Eq)];
}
static bool eval_cmp(Op op, i64 x, i64 y, bool wide) {
    u64 ux = wide ? u64(x) : u32(x), uy = wide ? u64(y) : u32(y);
    i64 sx = wide ? x : i32(x), sy = wide ? y : i32(y);
    switch (op) {
        case Op::Eq: return ux == uy;
        case Op::Ne: return ux != uy;
        case Op::Ult: return ux < uy;
        case Op::Ule: return ux <= uy;
        case Op::Ugt: return ux > uy;
        case Op::Uge: return ux >= uy;
        case Op::Slt: return sx < sy;
        case Op::Sle: return sx <= sy;
        case Op::Sgt: return sx > sy;
        default: return sx >= sy;
    }
}
static bool fold_binary(Op op, i64 x, i64 y, bool wide, i64& r) {
    u64 ux = wide ? u64(x) : u32(x), uy = wide ? u64(y) : u32(y);
    i64 sh = y & (wide ? 63 : 31);
    switch (op) {
        case Op::Add: r = i64(ux + uy); return true;
        case Op::Sub: r = i64(ux - uy); return true;
        case Op::Mul: r = i64(ux * uy); return true;
        case Op::And: r = x & y; return true;
        case Op::Or: r = x | y; return true;
        case Op::Xor: r = x ^ y; return true;
        case Op::Shl: r = i64(ux << sh); return true;
        case Op::Shr: r = i64(ux >> sh); return true;
        case Op::Sar: r = x >> sh; return true;
        default:
            if (!is_int_compare(op)) return false;
            r = eval_cmp(op, x, y, wide);
            return true;
    }
}

static const int TB = 8;  // tbaa classes 0 .. 7 (0 any) and the untyped one
struct Lvn {
    Ins* ins;                       // the instructions of this function by id
    i64 list[NB * BI];              // the ids of each block
    int count[NB];
    std::vector<i64> to;            // Replacer
    std::vector<i64> pool;
    ScopedValueTable table;
    ConstTable consts;
    i32 epoch[TB + 1], v0[TB + 1], ver = 1;
    struct Undo { i32* p; i32 old; };
    std::vector<Undo> undo;

    i64 resolve(i64 v) const {
        while (to[v]) v = to[v];
        return v;
    }
    void bump(i32& v) {
        undo.push_back({&v, v});
        v = ver++;
    }
    void bump_typed(i32* arr, int t) {
        if (t == 0) bump(arr[TB]);
        else bump(arr[t]), bump(arr[0]);
    }
    static i32 typed_ver(const i32* arr, int t) { return arr[t] > arr[TB] ? arr[t] : arr[TB]; }
    // a load or store holds its tbaa class in imm
    VKey load_key(i32 addr, Ty ty, int tb) const {
        i32 lo = typed_ver(v0, tb);
        return {i64(ty) | (i64(typed_ver(epoch, tb)) & 0xFFFFFFF) << 8, addr, lo, lo, Op::Load, ty};
    }
    void replace(i64 i, i64 hit) { to[i] = hit, ins[i].flags |= DEAD; }

    void visit(int b, bool join) {
        if (join) bump_typed(epoch, 0), bump_typed(v0, 0);
        for (int n = 0; n < count[b]; ++n) {
            i64 id = list[b * BI + n];
            Ins& i = ins[id];
            i.a = i32(resolve(i.a)), i.b = i32(resolve(i.b)), i.c = i32(resolve(i.c));
            if (i.op == Op::Load) {
                VKey k = load_key(i.a, i.ty, int(i.imm));
                if (i64 hit = table.find_or_insert(k, id)) replace(id, hit);
                continue;
            }
            if (i.op == Op::Store) {
                int tb = int(i.imm);
                bump_typed(epoch, tb), bump_typed(v0, tb);
                table.find_or_insert(load_key(i.a, i.ty, 0), i.b);
                if (tb) table.find_or_insert(load_key(i.a, i.ty, tb), i.b);
                continue;
            }
            if (!is_int_compare(i.op) && !is_int_alu(i.op) && i.op != Op::Mul && i.op != Op::Select) continue;
            if (i.nops == 2 && ins[i.a].op == Op::Const && ins[i.b].op == Op::Const) {
                i64 r;
                bool wide = ins[i.a].ty == Ty::I64;
                if (fold_binary(i.op, ins[i.a].imm, ins[i.b].imm, wide, r)) {
                    if (i.ty == Ty::I32) r = i32(r);
                    i.op = Op::Const, i.imm = r, i.a = i.b = 0, i.nops = 0, i.flags |= DEAD;
                    if (i64 hit = consts.enter(u64(r), u32(i.ty), id)) to[id] = hit;
                    else pool.push_back(id);
                    continue;
                }
            }
            VKey k{i.imm, i.a, i.b, i.c, i.op, i.ty};
            if ((is_commutative(i.op) || is_int_compare(i.op)) && k.a > k.b) {
                std::swap(k.a, k.b);
                if (is_int_compare(i.op)) k.op = mirrored(i.op);
            }
            if (i64 hit = table.find_or_insert(k, id)) {
                if (!(i.flags & NSW)) ins[hit].flags &= u8(~NSW);
                if (i.flags & INT_ADDR) ins[hit].flags |= INT_ADDR;
                replace(id, hit);
            }
        }
    }

    // all constants of the function into the pool, one of each
    void canonicalize_constants() {
        consts.open();
        for (int b = 0; b < NB; ++b) {
            int w = 0;
            for (int n = 0; n < count[b]; ++n) {
                i64 id = list[b * BI + n];
                Ins& i = ins[id];
                if (i.op != Op::Const) {
                    list[b * BI + w++] = id;
                    continue;
                }
                if (i64 hit = consts.enter(u64(i.imm), u32(i.ty), id)) to[id] = hit;
                else pool.push_back(id);
                i.flags |= DEAD;
            }
            count[b] = w;
        }
    }
    // Replacer::apply with drop
    void apply() {
        for (int b = 0; b < NB; ++b) {
            int w = 0;
            for (int n = 0; n < count[b]; ++n) {
                i64 id = list[b * BI + n];
                Ins& i = ins[id];
                if (i.flags & DEAD) continue;
                i.a = i32(resolve(i.a)), i.b = i32(resolve(i.b)), i.c = i32(resolve(i.c));
                list[b * BI + w++] = id;
            }
            count[b] = w;
        }
    }
    struct Frame { int child; usize table_mark, ver_mark; };
    void run(Ins* code, const i64* child, const i64* sibling, const i64* join) {
        ins = code;
        for (int b = 0; b < NB; ++b) {
            count[b] = b == NB - 1 ? NI - 1 - BI * (NB - 1) : BI;
            for (int n = 0; n < count[b]; ++n) list[b * BI + n] = b * BI + n + 1;
        }
        to.assign(NI, 0);
        pool.clear();
        undo.clear();
        ver = 1;
        for (int t = 0; t <= TB; ++t) epoch[t] = v0[t] = 0;
        canonicalize_constants();
        table.open(16 + NI);
        Frame st[NB];
        int sp = 0;
        visit(0, false);
        st[sp++] = {int(child[0]), 0, 0};
        while (sp) {
            Frame& fr = st[sp - 1];
            if (fr.child) {
                int c = fr.child;
                fr.child = int(sibling[c]);
                Frame in{int(child[c]), table.log_.size(), undo.size()};
                visit(c, join[c]);
                st[sp++] = in;
                continue;
            }
            table.rollback(fr.table_mark);
            while (undo.size() > fr.ver_mark) *undo.back().p = undo.back().old, undo.pop_back();
            --sp;
        }
        apply();
    }
};

int main() {
    std::vector<Ins> master(NF * NI), work(NI);
    std::vector<i64> child(NF * NB, 0), sibling(NF * NB, 0), join(NF * NB, 0);
    static const Op ops[16] = {Op::Add, Op::Add, Op::Add, Op::Sub, Op::Mul, Op::And, Op::Or, Op::Xor,
                               Op::Shl, Op::Shr, Op::Sar, Op::Eq, Op::Slt, Op::Sgt, Op::Ult, Op::Uge};
    u64 seed = 88172645463325252ull;
    for (int f = 0; f < NF; ++f) {
        i64 idom[NB] = {};
        for (int b = 1; b < NB; ++b) {
            seed = next(seed);
            i64 d = i64(b) - 1 - i64((seed >> 9) & 3);
            if (d < 0) d = 0;
            idom[b] = d;
            sibling[f * NB + b] = child[f * NB + d], child[f * NB + d] = b;
            join[f * NB + b] = ((seed >> 13) & 3) == 0;
        }
        for (int id = 1; id < NI; ++id) {
            int b = (id - 1) / BI;
            // an earlier value of this block or of a block that dominates it, often one of the first eight
            auto operand = [&]() -> i32 {
                seed = next(seed);
                i64 at = b, up = i64((seed >> 5) & 3);
                if (at * BI + 1 == id) up |= 1;
                while (up > 0 && at > 0) at = idom[at], --up;
                i64 room = at == b ? id - 1 - at * BI : BI;
                if (room > 8 && ((seed >> 11) & 3) != 0) room = 8;
                return i32(at * BI + 1 + i64((seed >> 20) & 0xFFFF) % room);
            };
            Ins& i = master[f * NI + id];
            seed = next(seed);
            u64 kind = (seed >> 7) & 31, r = seed >> 24;
            i.ty = seed >> 60 & 1 ? Ty::I64 : Ty::I32;
            i.flags = u8(((r >> 30) & 3) << 1);
            i.imm = 0, i.a = i.b = i.c = 0;
            if (id <= 6) {
                i.op = Op::Arg, i.imm = id, i.nops = 0;
            } else if (kind < 6 || id == b * BI + 1) {
                i.op = Op::Const, i.nops = 0, i.imm = i64(r & 63) - 8;
                if ((r >> 8 & 7) == 0) i.imm = i64(r & 0xFFFFF);
            } else if (kind < 10) {
                i.op = Op::Load, i.nops = 1, i.imm = i64(r & 7), i.a = operand();
            } else if (kind < 12) {
                i.op = Op::Store, i.nops = 2, i.imm = i64(r & 7), i.a = operand(), i.b = operand();
            } else if (kind < 14) {
                i.op = r & 1 ? Op::SExt : Op::ZExt, i.nops = 1, i.a = operand();
            } else if (kind == 14) {
                i.op = Op::Select, i.nops = 3, i.a = operand(), i.b = operand(), i.c = operand();
            } else {
                i.op = ops[r & 15], i.nops = 2, i.a = operand(), i.b = operand();
            }
        }
    }
    static Lvn lvn;
    u64 acc = 0;
    for (int r = 0; r < ROUNDS; ++r) {
        for (int f = 0; f < NF; ++f) {
            std::memcpy(work.data(), master.data() + f * NI, NI * sizeof(Ins));
            work[BI * (1 + r % (NB - 1)) + 1].imm ^= r;  // a constant: another input each round
            lvn.run(work.data(), child.data() + f * NB, sibling.data() + f * NB, join.data() + f * NB);
            u64 h = lvn.pool.size();
            for (int b = 0; b < NB; ++b) {
                h = (h ^ u64(lvn.count[b])) * 1099511628211ull;
                for (int n = 0; n < lvn.count[b]; ++n) {
                    const Ins& i = work[lvn.list[b * BI + n]];
                    h = (h ^ u64(i.imm) ^ (u64(u32(i.a)) | u64(u32(i.b)) << 32)) * 1099511628211ull;
                    h = (h ^ (u64(u32(i.c)) | u64(i.op) << 32 | u64(i.flags) << 56)) * 1099511628211ull;
                }
            }
            for (i64 id : lvn.pool) h = (h ^ u64(work[id].imm)) * 1099511628211ull;
            acc = (acc ^ h) * 1099511628211ull;
        }
    }
    std::printf("%020llu\n", (unsigned long long)(acc & 0x7fffffffffffffffull));
}
