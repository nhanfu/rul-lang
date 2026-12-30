// Contains code copied from FTLC (https://github.com/rysana-os/ftlc), MIT License, Copyright (c) 2026 Rysana, Inc.
// The symbol table workload of ../hashmap.rux. ThinVec is FTLC's own (src/support/containers.h, unmodified).
// UnorderedMap in containers.h is only an alias of std::unordered_map; the hash map FTLC itself has is
// __ftl_otable in src/rt/prelude/unordered.hpp, which other compilers cannot include. Its core (find, insert,
// erase, grow, reindex) is copied here for u64 keys, with nodes from a fixed pool with a free list.
#include <cstdio>
#include <cstdint>
#include <cstdlib>
#include "support/containers.h"
static inline u64 next(u64 x) { x ^= x << 13; x ^= x >> 7; x ^= x << 17; return x; }

static const u64 NAMES = 16384, OPS = 6000000;

struct Node {
    u64 key;
    u64 val;
    Node* bn;
    Node* next;
    Node* prev;
};
static Node pool[NAMES];

struct Table {
    static constexpr u64 mul = 0x9d0c6a52c20bd06fUL;
    Node** b = nullptr;
    u64 nb = 0;
    int sh = 0;
    i64 n = 0;
    Node *head = nullptr, *tail = nullptr, *spare = nullptr;
    Table() {
        for (u64 i = NAMES; i-- > 0;) pool[i].bn = spare, spare = &pool[i];
        reindex(16);
    }
    static u64 code(u64 k) { return k * mul; }
    Node* findCode(u64 k, u64 c) const {
        for (Node* p = b[c >> sh]; p; p = p->bn)
            if (p->key == k) return p;
        return nullptr;
    }
    Node* find(u64 k) const { return findCode(k, code(k)); }
    void place(Node* p, u64 c) {
        Node** q = b + (c >> sh);
        p->bn = *q;
        *q = p;
    }
    void unplace(Node* p, u64 c) {
        Node** q = b + (c >> sh);
        while (*q != p) q = &(*q)->bn;
        *q = p->bn;
    }
    void reindex(u64 cnt) {
        Node** fresh = static_cast<Node**>(std::calloc(cnt, sizeof(Node*)));
        std::free(b);
        b = fresh;
        nb = cnt;
        sh = 64 - __builtin_ctzl(cnt);
        for (Node* p = tail; p; p = p->prev) place(p, code(p->key));
    }
    // the node of k; `fresh` when it was not there
    Node* insert(u64 k, u64 v, bool& fresh) {
        u64 c = code(k);
        Node* f = findCode(k, c);
        fresh = !f;
        if (f) return f;
        if (u64(n) >= nb) reindex(nb * 2);
        Node* nd = spare;
        spare = nd->bn;
        nd->key = k, nd->val = v;
        nd->next = nullptr;
        nd->prev = tail;
        if (tail) tail->next = nd;
        else head = nd;
        tail = nd;
        place(nd, c);
        ++n;
        return nd;
    }
    void erase(Node* p) {
        unplace(p, code(p->key));
        if (p->prev) p->prev->next = p->next;
        else head = p->next;
        if (p->next) p->next->prev = p->prev;
        else tail = p->prev;
        --n;
        p->bn = spare, spare = p;
    }
};

static u64 names[NAMES];
static ThinVec<u64> uses[NAMES];

int main() {
    u64 seed = 88172645463325252ull, acc = 0;
    for (u64 i = 0; i < NAMES; ++i) seed = next(seed), names[i] = seed;
    Table t;
    ThinVec<u64> log;
    for (u64 r = 0; r < OPS; ++r) {
        seed = next(seed);
        u64 id = (seed >> 8) & (NAMES - 1), op = seed & 31;
        if (op < 6) {
            // declare a name; the log says what the scope added
            bool fresh;
            Node* p = t.insert(names[id], id, fresh);
            if (fresh) log.push_back(names[id]);
            else p->val ^= NAMES;
        } else if (op == 6) {
            // leave a scope: drop its last names
            for (int k = 0; k < 4 && !log.empty(); ++k) {
                u64 key = take_back(log);
                Node* p = t.find(key);
                ThinVec<u64>& u = uses[p->val & (NAMES - 1)];
                for (u64 x : u) acc = acc * 31 + x;
                u.clear();
                t.erase(p);
            }
        } else if (Node* p = t.find(names[id])) {
            // a use of a declared name
            acc += p->val;
            if (op < 16) uses[p->val & (NAMES - 1)].push_back(r);
        } else {
            ++acc;
        }
    }
    for (Node* p = t.head; p; p = p->next) acc = (acc ^ p->val) * 1099511628211ull;
    acc += t.n;
    std::printf("%020llu\n", (unsigned long long)(acc & 0x7fffffffffffffffull));
}
