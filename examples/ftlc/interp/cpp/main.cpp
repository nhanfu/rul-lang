// Contains code copied from FTLC (https://github.com/rysana-os/ftlc), MIT License, Copyright (c) 2026 Rysana, Inc.
// The core of FTLC src/front/sema_consteval.cpp (ConstEval: eval, eval_rest, operand, binary, binop_int,
// binop_div_shift, addr, load, store, call, call_with, exec, env_slot, env_push), copied onto flat node arrays:
// FTLC's version takes its own AST and types. int_op is FTLC's src/front/intarith.h, unmodified. Left out: classes,
// floats, bit-fields, addresses as integers, diagnostics, the memo table, `seek`. Signed overflow wraps and is counted,
// as FTLC does under -fwrapv (user_ub() false). Same programs and node layout as ../interp.rux.
#include <cstdio>
#include <cstdint>
#include <vector>
#include "front/intarith.h"
using namespace Ftl;

enum ExprKind : i64 {
    Int, VarRef, Neg, BitNot, LogNot, Deref,
    Add, Sub, Mul, Div, Rem, Shl, Shr, BitAnd, BitOr, BitXor, Eq, Ne, Lt, Le, Gt, Ge,
    LogAnd, LogOr, Assign, Cond, Call, Cast, Comma, PreInc, PostInc
};
enum StmtKind : i64 { Block, ExprS, Decl, If, While, For, Return, Break, Continue };
enum TypeKind : i64 { Bool, Char, UChar, Short, UShort, TInt, UInt, Long, ULong, Ptr };
enum Flow : i64 { Next, Ret, Brk, Cont };

struct Type { i64 kind, size, uns, integer; };
struct Expr { i64 kind, ty, a, b, c, ival, pad0, pad1; };          // Call: a function, b first of its args in list
struct Stmt { i64 kind, expr, body, els, init, step, first, count; };  // Decl: els is the variable
struct Var { i64 ty, slot; };
struct Slot { i64 v, val; };
struct Func { i64 body, ty, first, nparams; };                      // parameters are variables first ..
struct Blk { i64 base, size; };

static const Type types[10] = {{Bool, 1, 1, 1}, {Char, 1, 0, 1}, {UChar, 1, 1, 1}, {Short, 2, 0, 1}, {UShort, 2, 1, 1},
                               {TInt, 4, 0, 1}, {UInt, 4, 1, 1}, {Long, 8, 0, 1}, {ULong, 8, 1, 1}, {Ptr, 8, 1, 0}};
static const i64 NFUNC = 256, NBLK = 16, CELLS = 64, MAX_STEPS = 16384, ROUNDS = 20;
static const u64 M63 = 0x7fffffffffffffffull;

struct ConstEval {
    std::vector<Expr> ex;
    std::vector<Stmt> st;
    std::vector<Var> var;
    std::vector<Func> fn;
    std::vector<i64> list, mem;
    std::vector<Blk> blk;
    std::vector<Slot> env;
    std::vector<i64> argstack;
    i64 env_base = 0, steps = 0, ok = 1, ret = 0, depth = 0, wraps = 0;

    [[gnu::always_inline]] static i64 wrap(i64 v, const Type* t) {
        if (t->size >= 8 || !t->integer) return v;
        switch (t->size) {
            case 1: return t->kind == Bool ? v != 0 : t->uns ? i64(u8(v)) : i64(i8(v));
            case 2: return t->uns ? i64(u16(v)) : i64(i16(v));
            case 4: return t->uns ? i64{u32(v)} : i64{i32(v)};
            default: return v;
        }
    }
    [[gnu::noinline]] i64 fail() { return ok = 0; }
    Slot* env_slot(i64 v) {
        i64 h = var[v].slot;
        if (h >= env_base && h < i64(env.size()) && env[h].v == v) return &env[h];
        if (h == -1) return nullptr;
        for (i64 k = env.size(); k-- > env_base;)
            if (env[k].v == v) return var[v].slot = k, &env[k];
        return nullptr;
    }
    void env_push(i64 v, i64 val) {
        var[v].slot = env.size();
        env.push_back({v, val});
    }
    void reg_set(i64 v, i64 val) {
        val = wrap(val, &types[var[v].ty]);
        if (Slot* s = env_slot(v)) s->val = val;
        else env_push(v, val);
    }
    // the cell an address (block << 32 | byte offset) names, or -1
    i64 cell(i64 a) {
        u64 b = u64(a) >> 32, off = u32(a);
        if (b >= blk.size()) return fail(), -1;
        if (off + 8 > u64(blk[b].size) || (off & 7)) return fail(), -1;
        return blk[b].base + i64(off >> 3);
    }
    i64 load(i64 a) {
        i64 c = cell(a);
        return c < 0 ? 0 : mem[c];
    }
    void store(i64 a, i64 v) {
        i64 c = cell(a);
        if (c >= 0) mem[c] = v;
    }
    i64 addr(const Expr* e) {
        if (e->kind == Deref) return eval(&ex[e->a]);
        if (e->kind == Comma) return eval(&ex[e->a]), addr(&ex[e->b]);
        return fail();
    }
    i64 incremented(const Expr* e, i64 old) {
        i64 r;
        const Type* t = &types[e->ty];
        if (t->kind == TInt || t->kind == Long) {
            bool o = __builtin_add_overflow(old, e->ival, &r) || (t->size == 4 && r != i32(r));
            wraps += o;
        }
        return wrap(i64(u64(old) + u64(e->ival)), t);
    }
    bool truth(const Expr* e) { return eval(e) != 0; }

    i64 eval(const Expr* e) {
        if (++steps > MAX_STEPS) return fail();
        if (e->kind >= Add && e->kind <= Ge) return binary(e);
        switch (e->kind) {
            case Int: return e->ival;
            case VarRef:
                if (Slot* s = env_slot(e->a)) return s->val;
                break;
            case LogAnd: return truth(&ex[e->a]) ? truth(&ex[e->b]) : 0;
            case LogOr: return truth(&ex[e->a]) ? 1 : truth(&ex[e->b]);
            case Cond: return truth(&ex[e->a]) ? eval(&ex[e->b]) : eval(&ex[e->c]);
            case Call: return call(e);
            case Cast: return wrap(eval(&ex[e->a]), &types[e->ty]);
            case Assign:
                if (const Expr* l = &ex[e->a]; l->kind == VarRef)
                    if (Slot* r = env_slot(l->a)) {
                        usize k = usize(r - env.data());
                        i64 v = eval(&ex[e->b]);
                        if (!ok) return 0;
                        return env[k].val = wrap(v, &types[var[l->a].ty]), v;
                    }
                break;
            case PreInc:
            case PostInc:
                if (const Expr* l = &ex[e->a]; l->kind == VarRef)
                    if (Slot* r = env_slot(l->a)) {
                        i64 old = r->val, nv = incremented(e, old);
                        r->val = nv;
                        return e->kind == PreInc ? nv : old;
                    }
                break;
            default: break;
        }
        return eval_rest(e);
    }
    [[gnu::noinline]] i64 eval_rest(const Expr* e) {
        switch (e->kind) {
            case Neg: return wrap(i64(0 - u64(eval(&ex[e->a]))), &types[e->ty]);
            case BitNot: return wrap(~eval(&ex[e->a]), &types[e->ty]);
            case LogNot: return eval(&ex[e->a]) == 0;
            case Comma: eval(&ex[e->a]); return eval(&ex[e->b]);
            case Deref: {
                i64 a = addr(e);
                return ok ? load(a) : 0;
            }
            case Assign: {
                i64 v = eval(&ex[e->b]), a = addr(&ex[e->a]);
                if (ok) store(a, v);
                return v;
            }
            case PreInc:
            case PostInc: {
                i64 a = addr(&ex[e->a]);
                if (!ok) return 0;
                i64 old = load(a), nv = incremented(e, old);
                store(a, nv);
                return e->kind == PreInc ? nv : old;
            }
            default: return fail();
        }
    }
    i64 operand(const Expr* x) {
        if (steps >= MAX_STEPS) return eval(x);
        if (x->kind == Int) return ++steps, x->ival;
        if (x->kind == VarRef)
            if (Slot* s = env_slot(x->a)) return ++steps, s->val;
        return eval(x);
    }
    i64 binary(const Expr* e) {
        i64 a = operand(&ex[e->a]), b = operand(&ex[e->b]);
        if (!ok) return 0;
        return binop_int(e, a, b);
    }
    i64 binop_int(const Expr* e, i64 a, i64 b) {
        const Type* t = &types[e->ty];
        switch (e->kind) {
            case BitAnd: return wrap(a & b, t);
            case BitOr: return wrap(a | b, t);
            case BitXor: return wrap(a ^ b, t);
            case Eq: return a == b;
            case Ne: return a != b;
            default: break;
        }
        const Type *ta = &types[ex[e->a].ty], *tb = &types[ex[e->b].ty];
        bool u = ta->uns || (tb != ta && tb->uns);
        u64 ua = u64(a), ub = u64(b);
        if (ta->size == 4 && u) ua = u32(a), ub = u32(b);
        switch (e->kind) {
            case Add:
            case Sub:
            case Mul: {
                IntOp r = int_op(e->kind == Add ? '+' : e->kind == Sub ? '-' : '*', i64(ua), i64(ub), u, t->size * 8);
                if (r.ub && t->integer && (t->size == 4 || t->size == 8) && !t->uns) ++wraps;
                return wrap(r.v, t);
            }
            case Lt: return u ? ua < ub : a < b;
            case Le: return u ? ua <= ub : a <= b;
            case Gt: return u ? ua > ub : a > b;
            case Ge: return u ? ua >= ub : a >= b;
            default: return binop_div_shift(e, a, b, u, ua, ub);
        }
    }
    [[gnu::noinline]] i64 binop_div_shift(const Expr* e, i64 a, i64 b, bool u, u64 ua, u64 ub) {
        i64 k = e->kind;
        const Type* t = &types[e->ty];
        bool div = k == Div || k == Rem, neg = b < 0 && !types[ex[e->b].ty].uns;
        IntOp r = int_op(k == Div ? '/' : k == Rem ? '%' : k == Shl ? 'l' : 'r', u ? i64(ua) : a, u && div ? i64(ub) : b,
                         u, t->size * 8, neg);
        if (!r.ub) return wrap(r.v, t);
        if (div && !b) return fail();
        ++wraps;
        return wrap(r.v, t);
    }
    i64 call(const Expr* e) {
        const Func* f = &fn[e->a];
        if (depth >= 512) return fail();
        i64 na = f->nparams, base = argstack.size();
        for (i64 i = 0; i < na; ++i) {
            i64 v = eval(&ex[list[e->b + i]]);
            argstack.push_back(v);
        }
        i64 r = 0;
        if (ok) r = call_with(f, base);
        argstack.resize(base);
        return r;
    }
    i64 call_with(const Func* f, i64 base) {
        i64 saved_base = env_base, frame = env.size();
        env_base = frame;
        for (i64 i = 0; i < f->nparams; ++i) env_push(f->first + i, wrap(argstack[base + i], &types[var[f->first + i].ty]));
        ++depth;
        Flow fl = exec(f->body);
        --depth;
        i64 r = ret;
        env.resize(frame);
        env_base = saved_base;
        if (!ok) return 0;
        if (fl != Ret) return fail();
        return wrap(r, &types[f->ty]);
    }
    Flow exec(i64 si) {
        if (!ok || si < 0) return Next;
        if (++steps > MAX_STEPS) return fail(), Next;
        const Stmt* s = &st[si];
        switch (s->kind) {
            case Block:
                for (i64 i = 0; i < s->count; ++i) {
                    Flow f = exec(list[s->first + i]);
                    if (!ok || f != Next) return f;
                }
                return Next;
            case ExprS: eval(&ex[s->expr]); return Next;
            case Decl: {
                i64 val = eval(&ex[s->expr]);
                if (ok) reg_set(s->els, val);
                return Next;
            }
            case Return: ret = eval(&ex[s->expr]); return Ret;
            case If: return truth(&ex[s->expr]) ? exec(s->body) : exec(s->els);
            case While:
            case For: {
                if (s->kind == For) exec(s->init);
                while (ok) {
                    if (!truth(&ex[s->expr])) break;
                    Flow f = exec(s->body);
                    if (f == Ret) return f;
                    if (f == Brk) break;
                    if (s->step >= 0) eval(&ex[s->step]);
                    if (++steps > MAX_STEPS) return fail(), Next;
                }
                return Next;
            }
            case Break: return Brk;
            case Continue: return Cont;
            default: return fail(), Next;
        }
    }
};

// The program generator, in place of the parser.
struct Gen {
    ConstEval& ce;
    u64 seed = 88172645463325252ull;
    i64 fi = 0, first = 0, loop0 = 0, loops = 0, nest = 0;   // locals are first .. first + 5, loop counters after them
    i64 rnd(i64 n) {
        seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17;
        return i64((seed & M63) % u64(n));
    }
    i64 expr(i64 kind, i64 ty, i64 a, i64 b) { return ce.ex.push_back({kind, ty, a, b, -1, 0, 0, 0}), i64(ce.ex.size()) - 1; }
    i64 lit(i64 ty, i64 v) {
        i64 e = expr(Int, ty, -1, -1);
        ce.ex[e].ival = v;
        return e;
    }
    i64 stmt(i64 kind, i64 e, i64 body, i64 els) { return ce.st.push_back({kind, e, body, els, -1, -1, 0, 0}), i64(ce.st.size()) - 1; }
    i64 name(i64 v) { return expr(VarRef, ce.var[v].ty, v, -1); }
    i64 cast(i64 e, i64 ty) { return ce.ex[e].ty == ty ? e : expr(Cast, ty, e, -1); }
    i64 leaf() {
        i64 r = rnd(8);
        if (r < 3) return lit(TInt, rnd(200) - 40);
        if (r < 5 && loops > 0) return name(loop0 + rnd(loops));
        return name(first + rnd(6));
    }
    // an address: array block + 8 * (index & 63)
    i64 place(i64 d) {
        i64 at = expr(BitAnd, Long, cast(value(d), Long), lit(Long, CELLS - 1));
        i64 off = expr(Mul, Long, at, lit(Long, 8));
        return expr(Deref, Long, expr(Add, Ptr, lit(Ptr, rnd(NBLK) << 32), off), -1);
    }
    i64 value(i64 d) {
        if (d <= 0) return leaf();
        i64 r = rnd(32);
        if (r < 5) return leaf();
        i64 ty = TInt + rnd(4);
        if (r < 7) {
            i64 a = value(d - 1), k = expr(BitAnd, TInt, cast(value(d - 2), TInt), lit(TInt, 31));
            return expr(r == 5 ? Shl : Shr, ty, cast(a, ty), k);
        }
        if (r < 9) {
            i64 a = cast(value(d - 1), ty), b = expr(BitOr, ty, cast(value(d - 2), ty), lit(ty, 1));
            return expr(r == 7 ? Div : Rem, ty, a, b);
        }
        if (r < 20) {
            i64 op = r < 13 ? i64(Add) : r < 15 ? i64(Sub) : r < 17 ? i64(Mul) : BitAnd + (r - 17);
            i64 a = cast(value(d - 1), ty), b = cast(value(d - 1), ty);
            return expr(op, ty, a, b);
        }
        if (r < 23) return cond(d);
        if (r == 23) {
            i64 c = cond(d - 1), a = cast(value(d - 1), ty), b = cast(value(d - 1), ty);
            i64 e = expr(Cond, ty, c, a);
            ce.ex[e].c = b;
            return e;
        }
        if (r < 26) return expr(r == 24 ? Neg : BitNot, ty, cast(value(d - 1), ty), -1);
        if (r < 28) return place(d - 1);
        if (r == 28) {
            i64 to = rnd(5);
            return expr(Cast, to, value(d - 1), -1);
        }
        if (r == 29 && (fi & 7) > 0) {
            i64 f = fi - 1 - rnd(fi & 7), n = ce.fn[f].nparams, args[3];
            for (i64 i = 0; i < n; ++i) args[i] = value(d - 2);
            i64 at = ce.list.size();
            for (i64 i = 0; i < n; ++i) ce.list.push_back(args[i]);
            return expr(Call, ce.fn[f].ty, f, at);
        }
        i64 v = first + rnd(6), e = expr(r & 1 ? PreInc : PostInc, ce.var[v].ty, name(v), -1);
        ce.ex[e].ival = rnd(2) * 2 - 1;
        return e;
    }
    i64 cond(i64 d) {
        i64 r = rnd(8);
        if (r == 0 && d > 0) {
            i64 a = cond(d - 1), b = cond(d - 1);
            return expr(rnd(2) ? LogAnd : LogOr, Bool, a, b);
        }
        if (r == 1) return expr(LogNot, Bool, value(d - 1), -1);
        i64 ty = TInt + rnd(4), op = Eq + rnd(6), a = cast(value(d - 1), ty), b = cast(value(d - 1), ty);
        return expr(op, Bool, a, b);
    }
    i64 statement(i64 d) {
        i64 r = rnd(16);
        if (r < 8 || d <= 0) {
            i64 v = first + rnd(6), x = value(3);
            return stmt(ExprS, expr(Assign, ce.var[v].ty, name(v), cast(x, ce.var[v].ty)), -1, -1);
        }
        if (r < 10) {
            i64 p = place(1), x = cast(value(2), Long);
            return stmt(ExprS, expr(Assign, Long, p, x), -1, -1);
        }
        if (r < 13) {
            i64 c = cond(2);
            if (r == 10 && nest > 0) return stmt(If, c, stmt(rnd(2) ? Break : Continue, -1, -1, -1), -1);
            i64 a = block(d - 1, 1 + rnd(2)), b = rnd(2) ? block(d - 1, 1) : -1;
            return stmt(If, c, a, b);
        }
        if (loops >= 4) return stmt(ExprS, value(3), -1, -1);
        i64 v = loop0 + loops, init = stmt(Decl, lit(TInt, 0), -1, v);
        i64 c = expr(Lt, Bool, name(v), lit(TInt, 3 + rnd(12)));
        i64 step = expr(PreInc, TInt, name(v), -1);
        ce.ex[step].ival = 1;
        ++loops, ++nest;
        i64 b = block(d - 1, 2 + rnd(3));
        --nest;
        i64 s = stmt(For, c, b, -1);
        ce.st[s].init = init, ce.st[s].step = step;
        --loops;
        return s;
    }
    i64 block(i64 d, i64 n) {
        i64 items[8];
        for (i64 i = 0; i < n; ++i) items[i] = statement(d);
        return finish(items, n);
    }
    i64 finish(const i64* items, i64 n) {
        i64 s = stmt(Block, -1, -1, -1);
        ce.st[s].first = ce.list.size(), ce.st[s].count = n;
        for (i64 i = 0; i < n; ++i) ce.list.push_back(items[i]);
        return s;
    }
    void func() {
        first = ce.var.size();
        i64 np = 1 + rnd(3), items[8];
        for (i64 i = 0; i < 10; ++i) ce.var.push_back({i < 6 ? TInt + rnd(4) : i64(TInt), -1});
        loop0 = first + 6, loops = 0, nest = 0;
        i64 n = 0;
        for (i64 i = np; i < 6; ++i) items[n++] = stmt(Decl, lit(TInt, rnd(1000)), -1, first + i);
        items[n++] = block(3, 4);
        i64 ty = TInt + rnd(4), x = value(2);
        items[n++] = stmt(Return, cast(x, ty), -1, -1);
        ce.fn.push_back({finish(items, n), ty, first, np});
        ++fi;
    }
};

int main() {
    ConstEval ce;
    Gen g{ce};
    for (i64 i = 0; i < NFUNC; ++i) g.func();
    for (i64 b = 0; b < NBLK; ++b) ce.blk.push_back({b * CELLS, CELLS * 8});
    for (i64 i = 0; i < NBLK * CELLS; ++i) ce.mem.push_back(g.rnd(1000));
    u64 acc = 0;
    i64 done = 0;
    for (i64 r = 0; r < ROUNDS; ++r)
        for (i64 f = 0; f < NFUNC; ++f) {
            ce.env.clear(), ce.argstack.clear();
            ce.env_base = ce.steps = ce.depth = ce.ret = 0, ce.ok = 1;
            for (i64 i = 0; i < ce.fn[f].nparams; ++i) ce.argstack.push_back(g.rnd(100000));
            i64 v = ce.call_with(&ce.fn[f], 0);
            done += ce.ok;
            acc = (acc ^ u64(v) ^ u64(ce.steps)) * 1099511628211ull;
        }
    for (i64 x : ce.mem) acc = (acc ^ u64(x)) * 1099511628211ull;
    acc ^= u64(ce.wraps) ^ (u64(done) << 32);
#ifdef STATS
    std::fprintf(stderr, "ex %zu st %zu done %lld wraps %lld\n", ce.ex.size(), ce.st.size(), (long long)done, (long long)ce.wraps);
#endif
    std::printf("%020llu\n", (unsigned long long)(acc & M63));
}
