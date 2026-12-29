#!/usr/bin/env python3
"""Differential test of two Rux x86_64 toolchains on random programs.

usage: fuzz_x64.py OLD_BUILD_DIR NEW_BUILD_DIR [first_seed [count]] [--v12] [--flow] [--io] [--resize]


--v12 adds the builtins of .rl v1.2 (mul_high_u, div_u, load_le64, find_byte, ...); both builds need them.
--io adds channel, task, clock and C calls between the other statements (the instructions that the optimizing
backend leaves to the node by node one).
--resize adds arenas whose length changes: new, grow, free, drop and move, sometimes out of range (a trap).
--flow adds control flow: switch (BrTable), calls through function tables (CallIndirect), if as a value,
short If arms that a backend may turn into selects, recursion with calls of small functions, and depths at
the limit of the call stack (trap 78).

Each program is compiled with `rulc --dev` of both rux/build directories and run; standard output and the
exit code must be the same (a trap is an exit code, so traps must match too). A failing program is kept as
fuzz-SEED.rux in the current directory.
"""
import os, random, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor

BIG = [0, 1, 2, 3, 5, 7, 8, 63, 64, 127, 128, 255, 256, 1000, 65535, 2147483647, 2147483648, 4294967295,
       4294967296, 9223372036854775807, -1, -2, -128, -129, -2147483648, -2147483649, -9223372036854775807]


V12 = False
FLOW = False
IO = False
RESIZE = False


class Gen:
    def __init__(self, seed):
        self.r = random.Random(seed)
        self.funcs = []  # (name, nparams, cost)
        self.seed = seed

    def const(self):
        if self.r.random() < 0.6:
            return str(self.r.randrange(0, 70))
        v = self.r.choice(BIG)
        return str(v) if v >= 0 else f"(0 - {-v})"

    def expr(self, env, depth, calls):
        r = self.r
        if depth <= 0 or r.random() < 0.25:
            if env and r.random() < 0.75:
                return r.choice(env)
            return self.const()
        k = r.randrange(24 if V12 else 17)
        e = lambda: self.expr(env, depth - 1, calls)
        if k >= 17:
            return self.v12(k, e)
        # operations on constants only, which a backend may compute itself
        if k == 14:
            return f"({self.const()} {r.choice(['+', '-', '*', '&', '|', '^'])} {self.const()})"
        if k == 15:
            return f"({self.const()} {r.choice(['<<', '>>'])} {r.randrange(0, 64)})"
        if k == 16:
            what = r.choice(["arr[{}]".format(r.randrange(16)), "i64(bytes[{}])".format(r.randrange(32))])
            return f"({what} + {r.choice([4294967295, 1, 8, 4096])} * {e()} & 4294967295)"
        if k < 4:
            return f"({e()} {r.choice(['+', '-', '*', '&', '|', '^'])} {e()})"
        if k == 4:
            amount = str(r.randrange(0, 64)) if r.random() < 0.5 else f"({e()} & 63)"
            return f"({e()} {r.choice(['<<', '>>'])} {amount})"
        if k == 5:
            if r.random() < 0.35:
                # by a constant, which a backend may do with a multiply
                d = r.choice([2, 3, 5, 7, 10, 16, 48, 64, 100, 641, 1000, 65536, 1000000007, 2147483647, 1073741824,
                              r.randrange(2, 2147483647)])
                return f"({e()} {r.choice(['/', '%'])} {d})"
            if r.random() < 0.95:
                return f"({e()} {r.choice(['/', '%'])} (({e()} & 1023) + 1))"
            return f"({e()} {r.choice(['/', '%'])} {e()})"
        if k == 6:
            return f"i64({self.cond(env, depth - 1, calls)})"
        if k == 7:
            return f"i64(u8({e()} & 255) {r.choice(['<', '==', '>='])} u8({e()} & 255))"
        if k == 8:
            return f"arr[({e()}) & 15]"
        if k == 9:
            return f"i64(bytes[({e()}) & 31])"
        if k == 10 and calls:
            name, n, cost = r.choice(calls)
            return f"{name}({', '.join(self.expr(env, depth - 2, []) for _ in range(n))})"
        if k == 11:
            return f"i64(u8({e()} & 255))"
        if k == 12:
            return f"(0 - {e()})"
        return f"({e()} {r.choice(['+', '^'])} {self.const()})"

    def v12(self, k, e):
        r = self.r
        if k == 17:
            return f"mul_high_u({e()}, {e()})"
        if k == 18:
            by = f"(({e()} & 1023) + 1)" if r.random() < 0.9 else e()
            return f"{r.choice(['div_u', 'rem_u'])}({e()}, {by})"
        if k == 19:
            at = str(r.randrange(0, 121)) if r.random() < 0.4 else f"(({e()}) & 120)"
            return f"{r.choice(['load_le32', 'load_le64', 'load_be32'])}(text, {at})"
        if k == 20 and r.random() < 0.05:
            # may trap
            return f"load_le64(text, ({e()}) & 127)"
        # a scan of [lo, hi): lo <= 63 <= hi <= 128
        lo = str(r.randrange(0, 64)) if r.random() < 0.4 else f"(({e()}) & 63)"
        hi = str(r.randrange(63, 129)) if r.random() < 0.4 else f"((({e()}) & 63) + 64)"
        byte = str(r.randrange(0, 8)) if r.random() < 0.7 else e()
        if r.random() < 0.2:
            n = r.choice([str(r.randrange(0, 40)), e()])
            return f"rotr32({e()}, {n})"
        if r.random() < 0.3:
            byte = f"({r.randrange(0, 8)} | ({e()} << 8) | ({r.randrange(0, 8)} << 16))"
            return f"find_byte3(text, {lo}, {hi}, {byte})"
        return f"{r.choice(['find_byte', 'count_byte'])}(text, {lo}, {hi}, {byte})"

    def cond(self, env, depth, calls):
        r = self.r
        k = r.randrange(9)
        e = lambda: self.expr(env, depth - 1, calls)
        if k < 6 or depth <= 0:
            return f"({e()} {r.choice(['<', '<=', '>', '>=', '==', '!='])} {e()})"
        if k == 6:
            return f"(!{self.cond(env, depth - 1, calls)})"
        return f"({self.cond(env, depth - 1, calls)} {r.choice(['&&', '||'])} {self.cond(env, depth - 1, calls)})"

    def block(self, st, depth, indent, in_loop):
        out = []
        for _ in range(self.r.randrange(1, 5)):
            out += self.stmt(st, depth, indent, in_loop)
        return out

    def resize(self, pad, e):
        """One change of a growable arena, or an access to it: `grw` (i64, at most 40), `txt` (u8, at most 600)
        and `alt` (i64, the other side of a move). A length out of range traps now and then."""
        r = self.r
        name, cap, cast = r.choice([("grw", 40, False), ("txt", 600, True)])
        top = cap if cap == 40 else r.choice([8, 40, 200, 600])

        def count(limit):
            if r.random() < 0.5:
                return str(r.choice([0, 1, 2, 3, 7, 8, 9, 15, 16, 17, 31, 33]) % (limit + 1) if r.random() < 0.7 else limit)
            if r.random() < 0.98:
                return f"(({e()}) & {r.choice([x for x in (1, 7, 15, 31, 127, 511) if x <= limit])})"
            return f"(({e()}) & 1023) - 3"

        k = r.randrange(9)
        v = f"u8(({e()}) & 255)" if cast else e()
        at = f"(({e()}) & 1023) % len({name})"
        value = f"i64({name}[{at}])" if cast else f"{name}[{at}]"
        if k == 0:
            return [f"{pad}new({name}, {count(top)})"]
        if k == 1:
            return [f"{pad}if len({name}) < {cap - 8} {{", f"{pad}  grow({name}, {r.choice(['1', '1', '3', '8'])})", f"{pad}}}"]
        if k == 2:
            if r.random() < 0.9:
                return [f"{pad}if len({name}) + 1 <= {cap} {{", f"{pad}  grow({name}, 1)",
                        f"{pad}  {name}[len({name}) - 1] = {v}", f"{pad}}}"]
            return [f"{pad}grow({name}, {count(top)})"]
        if k == 3:
            return [f"{pad}{r.choice(['free', 'drop'])}({name})", f"{pad}new({name}, {count(top)})"]
        if k == 4:
            return [f"{pad}free({name})"]
        if k == 5:
            out = [f"{pad}drop(alt)", f"{pad}move(grw, alt)", f"{pad}if len(alt) > 0 {{",
                   f"{pad}  alt[0] = alt[len(alt) - 1] + {r.randrange(5)}", f"{pad}}}", f"{pad}move(alt, grw)",
                   f"{pad}new(alt, {r.randrange(0, 5)})"]
            if r.random() < 0.5:
                out += [f"{pad}drop(alt2)", f"{pad}move(alt, alt2)", f"{pad}new(alt, {count(40)})", f"{pad}if len(alt2) > 0 {{",
                        f"{pad}  arr[1] = alt2[0] + len(alt2)", f"{pad}}}", f"{pad}new(alt2, 0)"]
            return out
        if k == 6 and r.random() < 0.1:
            return [f"{pad}{name}[({e()}) & 7] = {v}"]
        if k in (6, 7):
            return [f"{pad}if len({name}) > 0 {{", f"{pad}  {name}[{at}] = {v}", f"{pad}}}"]
        return [f"{pad}if len({name}) > 0 {{", f"{pad}  arr[({e()}) & 15] = {value} + len({name})", f"{pad}}}"]

    def stmt(self, st, depth, indent, in_loop):
        r = self.r
        pad = "  " * indent
        env = st["env"]
        calls = st["calls"] if st["loop_depth"] == 0 else st["cheap"]
        if IO and st["vars"] and r.random() < 0.12:
            return self.io(st, pad)
        if RESIZE and r.random() < 0.3:
            return self.resize(pad, lambda: self.expr(env, 2, calls))
        k = r.randrange(19)
        e = lambda d=3: self.expr(env, d, calls)
        if FLOW and r.random() < 0.3:
            return self.flow(st, depth, indent, in_loop, calls)
        if k >= 16:
            return self.local(st, pad, e)
        if k >= 14:
            return self.switch(st, depth, indent, in_loop, e)
        if k >= 12:
            return self.loop(st, pad, e)
        if k < 4 and st["vars"]:
            op = r.choice(["=", "=", "+=", "-="])
            return [f"{pad}{r.choice(st['vars'])} {op} {e()}"]
        if k == 4:
            at = str(r.randrange(16)) if r.random() < 0.3 else f"({e(2)}) & 15"
            return [f"{pad}arr[{at}] = {e()}"]
        if k == 5:
            return [f"{pad}bytes[({e(2)}) & 31] = u8({e()} & 255)"]
        if k in (6, 7) and depth > 0:
            out = [f"{pad}if {self.cond(env, 2, calls)} {{"]
            out += self.block(st, depth - 1, indent + 1, in_loop)
            if r.random() < 0.4:
                out += [f"{pad}}} else {{"]
                out += self.block(st, depth - 1, indent + 1, in_loop)
            out += [f"{pad}}}"]
            return out
        if k == 8 and depth > 0 and st["loop_depth"] < 2:
            i = f"i{st['counters']}"
            st["counters"] += 1
            n = r.randrange(1, 12)
            st["decls"].append(i)
            out = [f"{pad}{i} = 0", f"{pad}while {i} < {n} @bound(16) {{", f"{pad}  {i} += 1"]
            st["loop_depth"] += 1
            env.append(i)
            out += self.block(st, depth - 1, indent + 1, True)
            env.pop()
            st["loop_depth"] -= 1
            out += [f"{pad}}}"]
            return out
        if k == 9 and in_loop:
            word = r.choice(["break", "continue"])
            return [f"{pad}if {self.cond(env, 2, calls)} {{", f"{pad}  {word}", f"{pad}}}"]
        if k == 10 and r.random() < 0.4:
            return [f"{pad}if {self.cond(env, 2, calls)} {{", f"{pad}  return {e()}", f"{pad}}}"]
        if st["vars"]:
            return [f"{pad}{r.choice(st['vars'])} = {e(4)}"]
        return [f"{pad}arr[0] = {e()}"]

    def io(self, st, pad):
        r = self.r
        e = self.expr(st["env"], 2, st["cheap"])
        v, w = r.choice(st["vars"]), r.choice(st["vars"])
        k = r.randrange(5)
        if k == 0:
            return [f"{pad}{v} += try_send(q, {e})"]
        if k == 1:
            return [f"{pad}if try_recv(q) == 1 {{", f"{pad}  {v} = {v} * 31 + recv_val(q)", f"{pad}}}"]
        if k == 2 and st["loop_depth"] == 0:
            h = f"i{st['counters']}"
            st["counters"] += 1
            st["decls"].append(h)
            return [f"{pad}{h} = spawn(twice, {e})", f"{pad}{v} = {v} * 7 + {w}", f"{pad}{w} += join({h})"]
        if k == 3:
            return [f"{pad}{v} += i64(sys_clock(1) > 0) + {w}"]
        return [f"{pad}{v} = labs({e}) + {w}"]

    def switch(self, st, depth, indent, in_loop, e):
        """A dense switch: few cases, many, gaps, a selector past the table on either side or a constant."""
        r = self.r
        pad = "  " * indent
        low = r.choice([0, 0, 1, 7, 100])
        span = r.choice([1, 2, 3, 4, 5, 6, 8, 12, 20, 40])
        values = r.sample(range(low, low + span), r.randrange(1, min(span, 14) + 1))
        k = r.randrange(8)
        if k == 0:
            sel = str(low + r.randrange(0, span + 2))
        elif k == 1:
            sel = e(2)
        elif k == 2:
            sel = f"i64(bytes[({e(1)}) & 31])"
        else:
            sel = f"((({e(2)}) & {r.choice([3, 7, 15, 31, 63])}) + {max(0, low - r.randrange(0, 3))})"
        out = [f"{pad}switch {sel} {{"]
        for v in values + ["else"]:
            body = []
            if depth > 0 and r.random() < 0.4:
                body = self.block(st, depth - 1, indent + 2, in_loop)
            elif st["vars"]:
                x = r.choice(st["vars"])
                body = [f"{pad}    {x} = {x} * 3 + {self.const()}"]
            elif r.random() < 0.8:
                body = [f"{pad}    arr[{r.randrange(16)}] += {self.const()}"]
            k = r.randrange(12)
            if k == 0:
                body += [f"{pad}    return {e(2)}"]
            elif k < 3 and in_loop:
                body += [f"{pad}    {r.choice(['break', 'continue'])}"]
            out += [f"{pad}  {v} => {{"] + body + [f"{pad}  }}"]
        return out + [f"{pad}}}"]

    def local(self, st, pad, e):
        """Accesses that x6/olocal leaves out or changes: the same few indexes again with stores, calls and grows
        between them, indexes with a known range, offsets from one index, branches on constants. Some trap."""
        r = self.r
        i = f"i{st['counters']}"
        j = f"i{st['counters'] + 1}"
        st["counters"] += 2
        st["decls"] += [i, j]
        vs = st["vars"]
        out = [f"{pad}{i} = {e(2)} & {r.choice([3, 7, 12, 15, 15])}",
               f"{pad}{j} = {r.choice([f'{e(2)} & 7', f'{e(2)} & 15', i, f'{i} * 1', f'({e(1)} & 63) % 16', f'({e(1)} & 63) / 4'])}"]
        names = ["arr", "arr2", "bytes", "arr", "bytes"] + (["gro", "gro", "grob"] if self.grows else [])
        a, b = r.choice(names), r.choice(names)
        far = 0.015

        def at():
            x = r.choice([i, i, j])
            c = r.random()
            if c < 0.45:
                return x
            if c < 0.6:
                return f"{x} + 0"
            if c < 0.6 + far:
                return f"{x} + {r.choice([1, 2, 16])}" if r.random() < 0.7 else f"{x} - 1"
            if c < 0.8:
                return f"({x} >> 1) + {r.choice([0, 1, 2, 3])}"
            if c < 0.9:
                return f"({x} & 3) * 3 + {r.choice([0, 1, 2])}"
            return str(r.randrange(8))

        def get(n):
            return f"{n}[{at()}]" if n not in ("bytes", "grob") else f"i64({n}[{at()}])"

        def put(n, v):
            return f"{n}[{at()}] = {v}" if n not in ("bytes", "grob") else f"{n}[{at()}] = u8({v} & 255)"

        def one(p, depth):
            k = r.randrange(15)
            if k < 4:
                return [p + put(r.choice([a, b]), r.choice([get(a), get(b), self.const(), i, e(1)]))]
            if k < 7 and vs:
                return [f"{p}{r.choice(vs)} = {r.choice(vs)} * 31 + {get(r.choice([a, b]))}"]
            if k == 7 and vs:
                x = r.choice(vs)
                return [f"{p}{x} = {x} {r.choice(['+ 0', '* 1', '- 0', '| 0', '^ 0', '& (0 - 1)', '* 3 + 1', '* 5', '* 9 - 2'])}"]
            if k == 8 and self.grows:
                g = r.choice(["gro", "grob"])
                n = r.choice(["0", "1", f"({i} & 1)", "3"])
                return [f"{p}if len({g}) < {r.choice([18, 24, 40])} {{", f"{p}  grow({g}, {n})", f"{p}}}"]
            if k == 9 and self.grows:
                x = r.choice([i, j, str(r.randrange(20))])
                return [f"{p}if {x} < len(gro) {{", f"{p}  gro[{x}] = gro[{x}] + len(gro)", f"{p}}}"]
            if k == 10 and st["calls"] and st["loop_depth"] == 0 and vs:
                name, n, _ = r.choice(st["calls"])
                return [f"{p}{r.choice(vs)} = {name}({', '.join(r.choice(vs + [i, j]) for _ in range(n))})"]
            if k == 11 and depth > 0:
                c = r.choice([f"{i} < {r.randrange(1, 16)}", f"{i} == {j}", "0 == 0", "1 < 0", f"{i} == {i}",
                              f"{get(a)} < {get(b)}", f"{j} != 0"])
                o = [f"{p}if {c} {{"] + body(p + "  ", depth - 1, 3)
                if r.random() < 0.5:
                    o += [f"{p}}} else {{"] + body(p + "  ", depth - 1, 3)
                return o + [f"{p}}}"]
            if k == 12 and depth > 0:
                z = f"i{st['counters']}"
                st["counters"] += 1
                st["decls"].append(z)
                move = r.choice([f"{j} = ({j} + 1) & 15", f"{i} = ({i} + 3) & 15", f"{i} = {j}", f"{j} = {get(a)} & 15"])
                if r.random() < 0.3:
                    head, last = "while 0 == 0 @bound(16) {", [f"{p}  break if {r.randrange(1, 6)} < {z}"]
                else:
                    head, last = f"while {z} < {r.randrange(1, 7)} @bound(16) {{", []
                return [f"{p}{z} = 0", p + head] + body(p + "  ", depth - 1, 4) + [f"{p}  {move}", f"{p}  {z} += 1"] + last + [f"{p}}}"]
            if k == 13 and vs:
                # a range that a branch gives, right at the end of the arena or past it
                x, n = r.choice(vs), r.choice([15, 16, 16, 16, 16, 16]) if r.random() < 0.9 else 17
                low = r.choice(["0 <= {x}", "0 < {x}", "0 - 1 < {x}"]).format(x=x)
                test = r.choice([f"{x} < {n}", f"{x} <= {n - 1}", f"{n} > {x}"])
                near = [f"{p}{x} = ({x} & {r.choice([1, 3])}) + {r.choice([12, 13, 14, 15])}"] if r.random() < 0.6 else []
                return near + [f"{p}if {low} {{", f"{p}  if {test} {{", f"{p}    arr[{x}] = arr[{x}] + arr2[{x}]", f"{p}  }}", f"{p}}}"]
            if k == 14 and r.random() < 0.5:
                n = r.choice([a, b])
                n = n if n in ("arr", "bytes") else "arr"
                near = [f"{p}{r.choice(vs)} += {get(n)}"] if vs else []
                return near + self.bulk(st, p) + near + near
            m = r.choice([1, 2, 4, 8, 16])
            return [f"{p}{put(r.choice([a, b]), f'({get(a)} & 255) {r.choice(["/", "%"])} {m}')}"]

        def body(p, depth, n):
            o = []
            for _ in range(r.randrange(1, n + 1)):
                o += one(p, depth)
            return o

        return out + body(pad, 2, 7) + [f"{pad}arr[{r.randrange(16)}] ^= {get(a)} + {j}"]

    def cell(self):
        return f"cel[{self.r.randrange(8)}]"

    def shift(self, st, pad):
        """A loop of a few trips whose counter indexes cel: what x6/oloop unrolls."""
        r = self.r
        j = f"i{st['counters']}"
        st["counters"] += 1
        st["decls"].append(j)
        kind = r.randrange(3)
        if kind == 0:
            top = 8 if r.random() < 0.02 else r.randrange(0, 8)
            low = r.randrange(0, 3)
            return [f"{pad}{j} = {top}", f"{pad}while {low} < {j} @bound(8) {{", f"{pad}  cel[{j}] = cel[{j} - 1]",
                    f"{pad}  {j} -= 1", f"{pad}}}"]
        start, end, step = r.randrange(0, 4), r.randrange(0, 20), r.randrange(1, 4)
        test = f"{j} {r.choice(['<', '<='])} {end}" if kind == 1 else f"{end} >= {j}"
        bound = 2 if r.random() < 0.02 else 64
        out = [f"{pad}{j} = {start}", f"{pad}while {test} @bound({bound}) {{",
               f"{pad}  cel[{j} & 7] = cel[({j} + {r.randrange(8)}) & 7] {r.choice(['+', '^', '-'])} {j}"]
        if st["vars"] and r.random() < 0.6:
            v = r.choice(st["vars"])
            out += [f"{pad}  {v} = {v} * 3 + {self.cell()} + {j}"]
        return out + [f"{pad}  {j} += {step}", f"{pad}}}", f"{pad}cel[{r.randrange(8)}] += {j}"]

    def loop(self, st, pad, e):
        """A counted loop over elements of cel at constant indexes: what x6/oloop keeps in registers."""
        r = self.r
        if r.random() < 0.4:
            return self.bulk(st, pad)
        if r.random() < 0.3:
            return self.rows(st, pad) if r.random() < 0.6 else self.counted(st, pad)
        if r.random() < 0.35 or st["loop_depth"] > 0:
            return self.shift(st, pad)
        i = f"i{st['counters']}"
        st["counters"] += 1
        st["decls"].append(i)
        n = r.randrange(0, 40)
        out = [f"{pad}{i} = 0", f"{pad}while {i} < {n} @bound(64) {{"]
        inner = pad + "  "
        for _ in range(r.randrange(1, 6)):
            k = r.randrange(6)
            if k == 0:
                out += [f"{inner}{self.cell()} = {self.cell()} {r.choice(['+', '^', '-', '*'])} {self.cell()}"]
            elif k == 1:
                out += [f"{inner}{self.cell()} += {e(2)}"]
            elif k == 2:
                st["loop_depth"] += 1
                out += self.shift(st, inner)
                st["loop_depth"] -= 1
            elif k == 3 and st["vars"]:
                out += [f"{inner}{r.choice(st['vars'])} += {self.cell()} + {i}"]
            elif k == 4:
                out += [f"{inner}arr[({i}) & 15] = {self.cell()}"]
            elif k == 5 and r.random() < 0.3:
                out += [f"{inner}{self.cell()} = cel[({e(1)}) & 7]"]
            else:
                out += [f"{inner}{self.cell()} = {self.const()}"]
        return out + [f"{inner}{i} += 1", f"{pad}}}"]

    def bulk(self, st, pad):
        """A loop that only copies and fills, inside its arenas or not: what x6/oloop does at once."""
        r = self.r
        j = f"i{st['counters']}"
        st["counters"] += 1
        st["decls"].append(j)
        low = r.randrange(3, 6) if r.random() < 0.99 else "(0 - 1)"
        high = r.randrange(0, 12) if r.random() < 0.96 else r.randrange(12, 34)
        # a bound the generator cannot see keeps the loop from being unrolled
        if st["vars"] and r.random() < 0.6:
            high = f"(({r.choice(st['vars'])} & {r.choice([3, 7, 7, 7, 15])}) + {r.choice([0, 3, 6])})"
        bound = r.choice([64, 64, 64, 17, 4])
        sizes = {"arr": 16, "arr2": 16, "bytes": 32, "bytes2": 32}

        def at(name):
            c = r.choice([0, 0, 0, 1, 2, 4, -1, -3])
            if r.random() < 0.2 and offsets:
                return f"{r.choice(offsets)} + {j}" if r.random() < 0.5 else f"{j} + {r.choice(offsets)}"
            if c == 0:
                return j
            return f"{j} {'+' if c > 0 else '-'} {abs(c)}"

        body = []
        before = []
        offsets = []
        values = []
        if r.random() < 0.6:
            p = f"i{st['counters']}"
            st["counters"] += 1
            st["decls"].append(p)
            seed = r.choice(st["vars"]) if st["vars"] else str(r.randrange(100))
            before.append(f"{pad}{p} = {seed} & {r.choice([1, 3, 7])}")
            offsets.append(p)
            values.append(p)
        for name in r.sample(list(sizes), r.randrange(1, 4)):
            kind = r.randrange(5)
            u8 = name.startswith("bytes")
            if kind < 3:
                if r.random() < 0.9:
                    src = r.choice([n for n in sizes if n.startswith("bytes") == u8])
                else:
                    src = r.choice(list(sizes))
                value = f"{src}[{at(src)}]"
                if src.startswith("bytes") != u8:
                    value = f"u8({value} & 255)" if u8 else f"i64({value})"
            elif kind == 3:
                value = f"u8({r.randrange(256)})" if u8 else self.const()
            elif st["vars"] and not u8:
                value = r.choice(st["vars"] + values)
            else:
                value = "u8(0)" if u8 else "0"
            body.append(f"{pad}  {name}[{at(name)}] = {value}")
        return before + [f"{pad}{j} = {low}", f"{pad}while {j} < {high} @bound({bound}) {{"] + body + [
            f"{pad}  {j} += 1", f"{pad}}}", f"{pad}arr[0] = arr[0] * 31 + {j}"]

    def counted(self, st, pad):
        """A counted loop that reads and writes arr and bytes at the counter and next to it, sometimes past the
        end or past its bound: what x6/oloop leaves unchecked only when it cannot trap."""
        r = self.r
        i = f"i{st['counters']}"
        st["counters"] += 1
        st["decls"].append(i)
        name, size = r.choice([("arr", 16), ("bytes", 32)])
        low = r.randrange(0, 4)
        high = r.randrange(0, size + 1) if r.random() < 0.95 else r.randrange(size, size + 3)
        step = r.randrange(1, 4)
        bound = r.choice([64, 64, 64, 8, 3])
        c = r.choice([0, 0, 1, -1, -low, 2, -3]) if r.random() < 0.9 else r.randrange(-6, 6)
        at = i if c == 0 else f"{i} {'+' if c > 0 else '-'} {abs(c)}"
        value = f"{name}[{at}]" if name == "arr" else f"i64({name}[{at}])"
        out = [f"{pad}{i} = {low}", f"{pad}while {i} < {high} @bound({bound}) {{"]
        if st["vars"]:
            v = r.choice(st["vars"])
            out += [f"{pad}  {v} = {v} * 31 + {value}"]
        if name == "arr":
            out += [f"{pad}  arr[{i}] = {value} + {i}"]
        else:
            out += [f"{pad}  bytes[{i}] = u8(({value} + {i}) & 255)"]
        return out + [f"{pad}  {i} += {step}", f"{pad}}}"]

    def arm(self, st, pad, calls):
        """A few assignments of cheap values: an If arm that may become a select."""
        r = self.r
        env = st["env"]
        out = []
        for _ in range(r.randrange(1, 4)):
            a = r.choice(env) if env else self.const()
            b = r.choice(env) if env and r.random() < 0.6 else self.const()
            value = r.choice([a, b, f"{a} + {b}", f"{a} - {b}", f"{a} ^ {b}", f"{a} * {b}", f"{a} >> 3",
                              f"i64({a} < {b})", f"{a} + 1"])
            if r.random() < 0.05:
                value = self.expr(env, 2, calls)
            if st["vars"] and r.random() < 0.85:
                out.append(f"{pad}{r.choice(st['vars'])} = {value}")
            else:
                out.append(f"{pad}{self.cell()} = {value}")
        return out

    def flow(self, st, depth, indent, in_loop, calls):
        r = self.r
        pad = "  " * indent
        env = st["env"]
        k = r.randrange(5)
        if k < 2:
            out = [f"{pad}if {self.cond(env, 2, [])} {{"] + self.arm(st, pad + "  ", calls)
            if r.random() < 0.5:
                out += [f"{pad}}} else {{"] + self.arm(st, pad + "  ", calls)
            elif r.random() < 0.3 and depth > 0:
                out += [f"{pad}  if {self.cond(env, 1, [])} {{"] + self.arm(st, pad + "    ", calls) + [f"{pad}  }}"]
            return out + [f"{pad}}}"]
        if k == 2 and st["vars"]:
            a, b = self.expr(env, 2, calls), self.expr(env, 2, calls)
            return [f"{pad}{r.choice(st['vars'])} = if {self.cond(env, 2, [])} @sig(i64) {{ {a} }} else {{ {b} }}"]
        if k == 3 and depth > 0:
            low = r.choice([0, 0, 1, 10])
            span = r.randrange(2, 10)
            sel = self.expr(env, 2, calls)
            if r.random() < 0.9:
                sel = f"(({sel}) & {r.choice([3, 7, 15])})"
            labels = [v for v in range(low, low + span) if r.random() < 0.8] or [low]
            r.shuffle(labels)
            out = [f"{pad}switch {sel} {{"]
            for v in labels:
                out.append(f"{pad}  {v} => {{")
                if r.random() < 0.6:
                    out += self.arm(st, pad + "    ", calls)
                else:
                    out += self.block(st, depth - 1, indent + 2, in_loop)
                out.append(f"{pad}  }}")
            out.append(f"{pad}  else => {{")
            out += self.arm(st, pad + "    ", calls)
            return out + [f"{pad}  }}", f"{pad}}}"]
        if st["vars"] and st["table"]:
            ix = self.expr(env, 2, [])
            if r.random() < 0.97:
                ix = f"(({ix}) & 3)"
            args = [self.expr(env, 1, []) for _ in range(st["table"])]
            if st["table"] == 4:
                # a variable among the first two of 4 arguments: rux puts its LocalGet between CallArg and
                # CallIndirect, which vfy refuses
                args[:2] = [f"({a} + 1)" for a in args[:2]]
            args = ", ".join(args)
            return [f"{pad}{r.choice(st['vars'])} = call ops{st['table']}[{ix}]({args})"]
        return [f"{pad}arr[0] = arr[0] + 1"]

    def tables(self):
        """Two tables of four functions, of 2 and of 4 parameters."""
        r = self.r
        text = []
        for n in (2, 4):
            params = [f"p{j}" for j in range(n)]
            names = []
            for k in range(4):
                name = f"t{n}_{k}"
                names.append(name)
                body = [f"fn {name}({', '.join(p + ': i64' for p in params)}) -> i64 {{"]
                if r.random() < 0.3:
                    body += ["  var i = 0", "  var s = p0", f"  while i < (p1 & 7) @bound(8) {{",
                             f"    s = s * 31 + {self.expr(params, 2, [])}", "    i += 1", "  }", "  return s"]
                else:
                    body += [f"  return {self.expr(params, 3, [])}"]
                text += body + ["}", ""]
            text += [f"fntable ops{n} = [{', '.join(names)}]", ""]
        return text

    def recursion(self):
        """A recursion that calls a small function on the way, so that the depth limit is met inside it."""
        r = self.r
        inner = self.expr(["a", "b"], 2, [])
        small = [f"fn leaf(a: i64, b: i64) -> i64 {{", f"  return {inner}", "}", ""]
        step = r.choice(["rec(n - 1, leaf(acc, n))", "leaf(rec(n - 1, acc), n)", "rec(n - 1, acc) + leaf(n, acc)"])
        stop = r.choice(["acc", "leaf(acc, 1)"])
        rec = ["fn rec(n: i64, acc: i64) -> i64 {", "  if n <= 0 {", f"    return {stop}", "  }",
               f"  return {step}", "}", ""]
        return small + rec
    def rows(self, st, pad):
        """A counted loop over one row of the word arenas, at a base the loop does not change plus the counter,
        sometimes past the end: what x6/oguard checks once before the loop."""
        r = self.r
        i = f"i{st['counters']}"
        b = f"i{st['counters'] + 1}"
        st["counters"] += 2
        st["decls"] += [i, b]
        low = r.randrange(0, 3)
        # mostly more trips than x6/oloop unrolls
        high = r.randrange(20, 33) if r.random() < 0.85 else r.randrange(1, 9)
        step = r.choice([1, 1, 1, 2, 3]) if high < 20 else 1
        x, y = r.choice(["lane", "wide"]), r.choice(["lane", "wide"])
        pick = r.random()
        if pick < 0.5:
            base = f"(({self.expr(st['env'], 1, st['cheap'])}) & 15)"
        elif pick < 0.75:
            base = str(r.randrange(0, 49 - high))
        else:
            # at, just past and far from the end of an arena
            base = r.choice(["(0 - 1)", "(0 - 3)", "9223372036854775807", str(48 - high), str(49 - high), str(50 - high)])
        out = [f"{pad}{b} = {base}", f"{pad}{i} = {low}", f"{pad}while {i} < {high} @bound(64) {{"]
        inner = pad + "  "
        if r.random() < 0.5:
            out += [f"{inner}{x}[{b} + {i}] = {y}[{b} + {i}] {r.choice(['|', '^', '+'])} wide[{i} + {r.randrange(3)}]"]
        if r.random() < 0.5:
            out += [f"{inner}let n{i} = {x}[{b} + {i}] ^ (wide[({b} & 7) * 2 + {i} % 16] & {y}[{b} + {i}])",
                    f"{inner}if n{i} != {y}[{b} + {i}] {{", f"{inner}  {y}[{b} + {i}] = n{i} + {i}"]
            if r.random() < 0.5:
                out += [f"{inner}}} else {{", f"{inner}  wide[{b} + {i}] += 1"]
            out += [f"{inner}}}"]
        if r.random() < 0.4:
            out += [f"{inner}if ({i} & 1) == 0 {{", f"{inner}  wide[{b} + {i} + {r.randrange(4)}] += {b}", f"{inner}}}"]
        if st["vars"] and r.random() < 0.6:
            v = r.choice(st["vars"])
            out += [f"{inner}{v} = {v} * 31 + {x}[{b} + {i}] + ({b} + {i})"]
        if r.random() < 0.15:
            out += [f"{inner}cel[{i} & 7] += {b} + {i}"]
        return out + [f"{inner}{i} += {step}", f"{pad}}}"]

    def func(self, index):
        r = self.r
        n = r.randrange(1, 5)
        name = f"f{index}"
        params = [f"p{j}" for j in range(n)]
        small = r.random() < 0.4
        nvars = r.randrange(0, 3) if small else r.randrange(2, 24)
        env = list(params)
        lines = []
        calls = list(self.funcs)
        cheap = [f for f in calls if f[2] == 0]
        st = {"env": env, "vars": [], "decls": [], "counters": 0, "loop_depth": 0, "calls": calls, "cheap": cheap,
              "table": r.choice([0, 2, 4]) if FLOW else 0}
        for j in range(nvars):
            lines.append(f"  var v{j} = {self.expr(env, 2, cheap)}")
            env.append(f"v{j}")
            st["vars"].append(f"v{j}")
        body = []
        for _ in range(r.randrange(0, 2) if small else r.randrange(2, 9)):
            body += self.stmt(st, 0 if small else 3, 1, False)
        total = " ^ ".join(env) if not small else self.expr(env, 3, cheap)
        head = [f"fn {name}({', '.join(p + ': i64' for p in params)}) -> i64 {{"]
        head += [f"  var {c} = 0" for c in st["decls"]]
        text = head + lines + body + [f"  return {total}", "}", ""]
        looping = st["counters"] > 0 or any(f"{f[0]}(" in "\n".join(text[1:]) for f in calls)
        self.funcs.append((name, n, 1 if looping else 0))
        return text

    def program(self):
        r = self.r
        # a program that grows an arena has no arena of fixed length for the backend
        self.grows = r.random() < 0.35
        text = ["cap STDIO | DIVERGE", "", "arena outb: u8 slot 0 len 32", "arena arr: i64 slot 1 len 16",
                "arena bytes: u8 slot 2 len 32", "arena cel: i64 slot 4 len 8",
                "arena arr2: i64 slot 5 len 16", "arena bytes2: u8 slot 6 len 32",
                "arena wide: i64 slot 12 len 48", "arena lane: i64 slot 13 len 48", ""]
        if V12:
            text.insert(-1, "arena text: u8 slot 3 len 128")
        if IO:
            text[0] = "cap STDIO | DIVERGE | TASK | CLOCK | FFI"
            text += ["chan q: cap 3 kind i64", "chan frames: cap 1 kind arena i64 max 16",
                     "arena box: i64 slot 11 min 0 max 16", 'extern "libc.so.6" fn labs(i64) -> i64', "",
                     "worker fn twice(x: i64) -> i64 {", "  return x * 2 + 1", "}", "",
                     "fn pass_box(n: i64) -> i64 effects(slot 11 owned->owned) {", "  drop(box)", "  new(box, n)",
                     "  var k = 0", "  while k < n @bound(16) {", "    if 0 <= k {", "      if k < len(box) {",
                     "        box[k] = n * 100 + k", "      }", "    }", "    k += 1", "  }",
                     "  let a = send(frames, box)", "  let b = recv(frames, box)", "  var s = a + b", "  k = 0",
                     "  while k < len(box) @bound(16) {", "    if 0 <= k {", "      if k < len(box) {",
                     "        s = s * 31 + box[k]", "      }", "    }", "    k += 1", "  }", "  return s", "}", ""]
        if RESIZE:
            text[-1:-1] = ["arena grw: i64 slot 20 min 0 max 40", "arena txt: u8 slot 21 min 0 max 600",
                           "arena alt: i64 slot 22 min 0 max 40", "arena alt2: i64 slot 23 min 0 max 40"]
        if self.grows:
            text[-1:] = ["arena gro: i64 slot 7 min 16 max 64", "arena grob: u8 slot 8 min 16 max 64", ""]
        recursive = FLOW and r.random() < 0.5
        if FLOW:
            text += self.tables()
            if recursive:
                text += self.recursion()
        for i in range(r.randrange(2, 7)):
            text += self.func(i)
        text += ["fn show(x: i64) -> i64 {", "  var i = 0", "  while i < 16 @bound(16) {",
                 "    let d = (x >> ((15 - i) * 4)) & 15", "    var c = d + 48", "    if d > 9 {", "      c = d + 87", "    }",
                 "    outb[i] = u8(c)", "    i += 1", "  }", "  outb[16] = u8(10)", "  sys_write(1, outb, 0, 17)", "  return 0", "}", ""]
        text += ["entry fn main() -> i64 {", "  var h = 0"]
        if IO:
            text += ["  h += try_send(q, 1) + try_recv(q)"]
        if V12:
            mul = r.randrange(1, 9)
            text += ["  var t = 0", "  while t < 128 @bound(128) {", f"    text[t] = u8(((t * {mul}) >> 1) & 7)", "    t += 1", "  }"]
        for name, n, _ in self.funcs:
            for _ in range(2):
                text.append(f"  h = h * 1000003 + {name}({', '.join(self.const() for _ in range(n))})")
                text.append("  show(h)")
                if IO:
                    text.append(f"  h = h * 37 + pass_box({r.randrange(0, 17)})")
        if self.grows:
            text += ["  var g = 0", "  while g < len(gro) @bound(64) {", "    h = h * 31 + gro[g]", "    g += 1", "  }",
                     "  show(h + len(gro) * 100 + len(grob))", "  g = 0", "  while g < len(grob) @bound(64) {",
                     "    h = h * 31 + i64(grob[g])", "    g += 1", "  }", "  show(h)"]
        if recursive:
            # main is depth 1, so rec(4094, ..) is the last that fits with its call of leaf
            depths = [r.randrange(0, 50), r.choice([4090, 4092, 4093]), r.choice([4093, 4094, 4094, 4095, 4096, 5000])]
            for n in depths if r.random() < 0.3 else depths[:1]:
                text.append(f"  h = h * 31 + rec({n}, h)")
                text.append("  show(h)")
        text += ["  var w = 0", "  while w < 48 @bound(48) {", "    h = h * 37 + wide[w] + lane[w]", "    w += 1", "  }"]
        text += ["  var k = 0", "  while k < 16 @bound(16) {", "    h = h * 31 + arr[k] + i64(bytes[k]) + i64(bytes[k + 16])",
                 "    k += 1", "  }", "  show(h)", "  k = 0", "  while k < 8 @bound(8) {", "    show(cel[k])",
                 "    k += 1", "  }", "  k = 0", "  while k < 16 @bound(16) {",
                 "    h = h * 31 + arr2[k] + i64(bytes2[k]) * 7 + i64(bytes2[k + 16])", "    k += 1", "  }", "  show(h)"]
        if RESIZE:
            for name in ("grw", "txt"):
                value = f"i64({name}[k])" if name == "txt" else f"{name}[k]"
                text += ["  k = 0", f"  while k < len({name}) @bound(600) {{", f"    h = h * 31 + {value}",
                         "    k += 1", "  }", f"  show(h + len({name}))"]
        text += ["  return h & 63", "}", ""]
        return "\n".join(text)


def run(build, src, out):
    c = subprocess.run([os.path.join(build, "rulc"), "--dev", src, out], capture_output=True, text=True, timeout=120)
    if c.returncode != 0:
        return ("compile", c.returncode, (c.stderr + c.stdout)[-600:])
    try:
        p = subprocess.run([out], capture_output=True, timeout=20)
    except subprocess.TimeoutExpired:
        return ("timeout",)
    return ("run", p.returncode, p.stdout)


def one(args):
    old, new, seed, tmp = args
    src = os.path.join(tmp, f"fuzz-{seed}.rux")
    text = Gen(seed).program()
    open(src, "w").write(text)
    a = run(old, src, os.path.join(tmp, f"old-{seed}"))
    b = run(new, src, os.path.join(tmp, f"new-{seed}"))
    for f in (f"old-{seed}", f"new-{seed}"):
        if os.path.exists(os.path.join(tmp, f)):
            os.remove(os.path.join(tmp, f))
    if a[0] == "compile" and b[0] == "compile":
        return (seed, "rejected", a[2])
    if a != b and a[0] != "timeout":
        open(f"fuzz-{seed}.rux", "w").write(text)
        return (seed, "DIFF", f"old={str(a)[:600]}\nnew={str(b)[:600]}")
    return (seed, "trap" if a[0] == "run" and a[1] in range(64, 100) else "ok", "")


def main():
    global V12, FLOW, IO, RESIZE
    if "--flow" in sys.argv:
        FLOW = True
        sys.argv.remove("--flow")
    if "--io" in sys.argv:
        IO = True
        sys.argv.remove("--io")
    if "--resize" in sys.argv:
        RESIZE = True
        sys.argv.remove("--resize")
    if "--v12" in sys.argv:
        V12 = True
        sys.argv.remove("--v12")
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    old, new = os.path.abspath(sys.argv[1]), os.path.abspath(sys.argv[2])
    first = int(sys.argv[3]) if len(sys.argv) > 3 else 1
    count = int(sys.argv[4]) if len(sys.argv) > 4 else 200
    tally = {}
    with tempfile.TemporaryDirectory() as tmp, ThreadPoolExecutor(os.cpu_count()) as pool:
        for seed, status, info in pool.map(one, [(old, new, s, tmp) for s in range(first, first + count)]):
            tally[status] = tally.get(status, 0) + 1
            if status == "DIFF" and tally[status] <= 5:
                print(f"seed {seed}: {info}")
            if status == "rejected" and tally[status] <= 2:
                print(f"seed {seed} rejected by both: {info}")
    print(tally)
    sys.exit(1 if tally.get("DIFF") else 0)


if __name__ == "__main__":
    main()
