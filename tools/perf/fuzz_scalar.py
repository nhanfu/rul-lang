#!/usr/bin/env python3
"""Differential test of the scalar opcodes, every lane, on random .rul programs.

usage: fuzz_scalar.py REF_BUILD_DIR NEW_BUILD_DIR [first_seed [count]]

Covers ConstI64, ConstF64, LocalGet, LocalSet, Add, Sub, Mul, Div, Rem, BitAnd, BitOr, BitXor, Shl, ShrU,
ShrS, CmpGt, CmpLt, CmpLtU, CmpEq, MaskAnd, MaskOr, MaskNot, Cast, RoundF32, MulHiU, DivU, RemU and RotR32
on i64, u8, mask and f64, which rux source cannot all reach (it has no u8 arithmetic). Each program is
assembled, verified and compiled by both builds; standard output (the 8 bytes of the result) and the exit
code must match. The best reference is a build without the optimizing generator: copy rux/ and stdlib/,
set `opt = 0` in rux/x64.rux and run rux/bootstrap.sh. A failing program is kept as fuzz-SEED.rul.
"""
import os, random, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor

I64 = [0, 1, -1, 2, 3, 5, 7, 8, 9, 10, 11, 13, 16, 31, 32, 63, 64, 100, 127, 128, 255, 256, 641, 1000,
       1000000007, 6700417, 2147483647, 2147483648, -2147483648, 4294967295, 4294967296, 4294967297,
       4611686018427387904, 9223372036854775807, -2, -3, -7, -8, -10, -128, -1000000007,
       -4611686018427387904, -9223372036854775807]
F64 = ["0.0", "1.0", "-1.0", "0.5", "1.5", "3.0", "0.1", "255.0", "256.0", "1000000.25", "-2.5",
       "9223372036854775807.0", "-9223372036854775808.0", "1e300", "-1e300", "1e-310"]
SLOTS = {"i64": range(4, 10), "u8": range(10, 14), "mask": range(14, 18), "f64": range(18, 26)}
TY = {"i64": "i64x1", "u8": "u8x1", "mask": "maskx1", "f64": "f64x1"}
PARAMS = ["i64", "f64"]


class Fn:
    def __init__(self, gen, name, params, ret):
        self.g, self.r = gen, gen.r
        self.name, self.params, self.ret = name, params, ret
        self.lines = []
        self.n = 0
        self.pool = {t: [] for t in SLOTS}
        self.loops = 0

    def emit(self, text):
        self.lines.append(text)

    def node(self, ty, text):
        self.n += 1
        name = f"$v{self.n}"
        self.emit(f"{name} = {text}")
        if ty:
            self.pool[ty].append(name)
        return name

    def const(self, ty):
        r = self.r
        if ty == "f64":
            return self.node("f64", f"ConstF64 {r.choice(F64)}")
        if ty == "mask":
            # the verifier has no cast to a mask: a compare makes one
            a = self.const("i64")
            b = self.const("i64")
            return self.node(ty, f"{r.choice(['CmpGt', 'CmpLt', 'CmpEq'])} maskx1 {a} {b}")
        v = r.choice(I64) if r.random() < 0.6 else r.getrandbits(64) - (1 << 63) if r.random() < 0.3 else r.randrange(70)
        if ty == "i64":
            return self.node("i64", f"ConstI64 {v}")
        c = self.node(None, f"ConstI64 {v}")
        return self.node(ty, f"Cast {TY[ty]} {c}")

    def get(self, ty, slot=None):
        if slot is None:
            slot = self.r.choice([s for s in SLOTS[ty]] + [k for k, t in enumerate(self.params) if t == ty])
        return self.node(ty, f"LocalGet {TY[ty]} {slot}")

    def value(self, ty):
        r = self.r
        k = r.random()
        if k < 0.55 and self.pool[ty]:
            # mostly recent values, sometimes an old one, which stays live for long
            if r.random() < 0.8:
                return r.choice(self.pool[ty][-6:])
            return r.choice(self.pool[ty])
        if k < 0.75:
            return self.const(ty)
        return self.get(ty)

    def divisor(self, ty):
        r = self.r
        k = r.random()
        if k < 0.6:
            c = self.const(ty)
            if r.random() < 0.97:
                # a zero or -1 divisor would end most programs early
                v = r.choice([x for x in I64 if x not in (0, -1)])
                if ty == "u8":
                    v = r.randrange(1, 256)
                    d = self.node(None, f"ConstI64 {v}")
                    return self.node(ty, f"Cast u8x1 {d}")
                return self.node(ty, f"ConstI64 {v}")
            return c
        v = self.value(ty)
        if r.random() < 0.98:
            m = self.node(None, "ConstI64 63")
            one = self.node(None, "ConstI64 1")
            if ty == "u8":
                m = self.node(None, f"Cast u8x1 {m}")
                one = self.node(None, f"Cast u8x1 {one}")
            v = self.node(None, f"BitAnd {TY[ty]} {v} {m}")
            return self.node(ty, f"Add {TY[ty]} {v} {one}")
        return v

    def guarded_f2i(self, ty, x):
        """x in range: Cast; otherwise 7. ty is i64 or u8."""
        lo, hi = ("-1.0", "255.0") if ty == "u8" else ("-1e15", "1e15")
        a = self.node("f64", f"ConstF64 {lo}")
        b = self.node("f64", f"ConstF64 {hi}")
        c = self.node(None, f"CmpGt maskx1 {x} {a}")
        d = self.node(None, f"CmpLt maskx1 {x} {b}")
        e = self.node(None, f"MaskAnd maskx1 {c} {d}")
        slot = SLOTS[ty][0]
        seven = self.const(ty)
        self.emit(f"_ = LocalSet {TY[ty]} {slot} {seven}")
        self.emit(f"If {e}")
        y = self.node(None, f"Cast {TY[ty]} {x}")
        self.emit(f"_ = LocalSet {TY[ty]} {slot} {y}")
        self.emit("End")
        return self.get(ty, slot)

    def op(self):
        r = self.r
        ty = r.choice(["i64", "i64", "i64", "u8", "mask", "f64", "f64", "f64"])
        T = TY[ty]
        if ty == "i64":
            k = r.randrange(16)
            a = self.value("i64")
            if k < 5:
                return self.node(ty, f"{r.choice(['Add', 'Sub', 'Mul', 'BitAnd', 'BitOr', 'BitXor'])} {a} {self.value(ty)}")
            if k < 7:
                return self.node(ty, f"{r.choice(['Shl', 'ShrU', 'ShrS'])} {a} {self.value(ty)}")
            if k < 9:
                return self.node(ty, f"{r.choice(['Div', 'Rem'])} {a} {self.divisor(ty)}")
            if k < 11:
                return self.node(ty, f"{r.choice(['DivU', 'RemU'])} {a} {self.divisor(ty)}")
            if k == 11:
                return self.node(ty, f"{r.choice(['MulHiU', 'RotR32'])} {a} {self.value(ty)}")
            if k == 12:
                # the shapes that become one lea
                c = self.node(None, f"ConstI64 {r.choice([1, 2, 3, 5, 9])}")
                t = self.node(None, f"{r.choice(['Shl', 'Mul'])} {a} {c}")
                d = self.node(None, f"ConstI64 {r.choice([0, 1, 7, 100, -5, 2147483647])}")
                return self.node(ty, f"Add {t} {d}")
            if k == 13:
                src = r.choice(["u8", "mask"])
                return self.node(ty, f"Cast {self.value(src)}")
            if k == 14:
                if r.random() < 0.97:
                    return self.guarded_f2i("i64", self.value("f64"))
                return self.node(ty, f"Cast {self.value('f64')}")
            c = self.node(None, f"ConstI64 {r.choice([255, 127, 0, 4294967295])}")
            t = self.node(None, f"BitAnd {a} {c}")
            u = self.node("u8", f"Cast u8x1 {t}")
            return self.node(ty, f"Cast {u}")
        if ty == "u8":
            k = r.randrange(10)
            if k < 5:
                return self.node(ty, f"{r.choice(['Add', 'Sub', 'Mul', 'BitAnd', 'BitOr', 'BitXor'])} {T} {self.value(ty)} {self.value(ty)}")
            if k == 5:
                return self.node(ty, f"{r.choice(['Shl', 'ShrU'])} {T} {self.value(ty)} {self.value(ty)}")
            if k == 6:
                return self.node(ty, f"{r.choice(['Div', 'Rem'])} {T} {self.value(ty)} {self.divisor(ty)}")
            if k == 7:
                if r.random() < 0.97:
                    return self.guarded_f2i("u8", self.value("f64"))
                return self.node(ty, f"Cast {T} {self.value('f64')}")
            return self.node(ty, f"Cast {T} {self.value('i64')}")
        if ty == "mask":
            k = r.randrange(8)
            if k < 3:
                src = r.choice(["i64", "i64", "u8", "f64"])
                return self.node(ty, f"{r.choice(['CmpGt', 'CmpLt', 'CmpEq'])} {T} {self.value(src)} {self.value(src)}")
            if k == 3:
                return self.node(ty, f"CmpLtU {T} {self.value('i64')} {self.value('i64')}")
            if k == 4:
                return self.node(ty, f"MaskNot {T} {self.value(ty)}")
            if k < 7:
                return self.node(ty, f"{r.choice(['MaskAnd', 'MaskOr'])} {T} {self.value(ty)} {self.value(ty)}")
            return self.node(ty, f"MaskNot {T} {self.value(ty)}")
        k = r.randrange(10)
        if k < 6:
            return self.node(ty, f"{r.choice(['Add', 'Sub', 'Mul', 'Div'])} {T} {self.value(ty)} {self.value(ty)}")
        if k == 6:
            return self.node(ty, f"RoundF32 {T} {self.value(ty)}")
        return self.node(ty, f"Cast {T} {self.value(r.choice(['i64', 'i64', 'u8']))}")

    def memory(self):
        r = self.r
        ty, slot = r.choice([("f64", 0), ("i64", 1), ("u8", 2)])
        if r.random() < 0.5:
            i = self.node(None, f"ConstI64 {r.randrange(8)}")
        else:
            m = self.node(None, "ConstI64 7")
            i = self.node(None, f"BitAnd {self.value('i64')} {m}")
        if r.random() < 0.5:
            self.node(ty, f"RegionLoad {TY[ty]} {slot} {i}")
        else:
            self.emit(f"RegionStore {TY[ty]} {slot} {i} {self.value(ty)}")

    def statements(self, count, depth):
        r = self.r
        for _ in range(count):
            k = r.random()
            if k < 0.55:
                self.op()
            elif k < 0.70:
                ty = r.choice(list(SLOTS))
                # the first slot of a type is guarded_f2i's scratch
                self.emit(f"_ = LocalSet {TY[ty]} {r.choice(SLOTS[ty])} {self.value(ty)}")
            elif k < 0.78:
                self.memory()
            elif k < 0.86 and depth < 2:
                cond = self.value("mask")
                if r.random() < 0.6:
                    src = r.choice(["i64", "u8", "f64"])
                    cond = self.node("mask", f"{r.choice(['CmpGt', 'CmpLt', 'CmpEq'])} maskx1 {self.value(src)} {self.value(src)}")
                    cond = self.node("mask", f"MaskNot maskx1 {cond}") if r.random() < 0.3 else cond
                    # a compare read by the branch only is joined with it
                    self.pool["mask"].pop()
                self.emit(f"If {cond}")
                self.block(depth)
                if r.random() < 0.6:
                    self.emit("Else")
                    self.block(depth)
                self.emit("End")
            elif k < 0.93 and depth < 2:
                self.loop(depth)
            elif self.g.helpers and depth < 2:
                name, params, ret = r.choice(self.g.helpers)
                args = ", ".join(self.value(t) for t in params)
                self.node(ret, f"Call {TY[ret]} {name}({args})")
            else:
                self.op()

    def block(self, depth):
        saved = {t: list(v) for t, v in self.pool.items()}
        self.statements(self.r.randrange(1, 6), depth + 1)
        self.pool = saved

    def loop(self, depth):
        r = self.r
        counter = 30 + self.loops
        self.loops += 1
        if counter > 60:
            return
        trips = r.choice([1, 2, 3, 8, 16, 17, 25])
        zero = self.node(None, "ConstI64 0")
        self.emit(f"_ = LocalSet i64x1 {counter} {zero}")
        saved = {t: list(v) for t, v in self.pool.items()}
        self.emit("Block")
        self.emit("Loop")
        c = self.node(None, f"LocalGet i64x1 {counter}")
        last = self.node(None, f"ConstI64 {trips - 1}")
        done = self.node(None, f"CmpGt maskx1 {c} {last}")
        self.emit(f"BrIf {done} 1")
        self.statements(r.randrange(1, 7), depth + 1)
        c = self.node(None, f"LocalGet i64x1 {counter}")
        one = self.node(None, "ConstI64 1")
        nxt = self.node(None, f"Add {c} {one}")
        self.emit(f"_ = LocalSet i64x1 {counter} {nxt}")
        self.emit("Br 0")
        self.emit("End")
        self.emit("End")
        self.pool = saved

    def mix(self, h, v):
        k = self.node(None, "ConstI64 1099511628211")
        t = self.node(None, f"Mul {h} {k}")
        return self.node(None, f"BitXor {t} {v}")

    def build(self):
        r = self.r
        for ty, slots in SLOTS.items():
            for s in slots:
                v = self.const(ty)
                self.emit(f"_ = LocalSet {TY[ty]} {s} {v}")
        main = self.name is None
        if main:
            for i in range(8):
                for ty, slot in (("f64", 0), ("i64", 1), ("u8", 2)):
                    v = self.const(ty)
                    k = self.node(None, f"ConstI64 {i}")
                    self.emit(f"RegionStore {TY[ty]} {slot} {k} {v}")
        self.statements(r.randrange(20, 60) if main else r.randrange(2, 14), 0 if main else 1)
        # the result: an i64 hash of every local, or one f64 local bit for bit
        if self.ret == "f64":
            out = self.get("f64", r.choice(SLOTS["f64"]))
        else:
            out = self.node(None, "ConstI64 1469598103934665603")
            for ty in ("i64", "u8", "mask"):
                for s in SLOTS[ty]:
                    v = self.node(None, f"LocalGet {TY[ty]} {s}")
                    if ty != "i64":
                        v = self.node(None, f"Cast {v}")
                    out = self.mix(out, v)
            for s in SLOTS["f64"]:
                x = self.node(None, f"LocalGet f64x1 {s}")
                out = self.mix(out, self.guarded_f2i("i64", x))
                y = self.node(None, f"LocalGet f64x1 {r.choice(SLOTS['f64'])}")
                for cmp in ("CmpGt", "CmpLt", "CmpEq"):
                    m = self.node(None, f"{cmp} maskx1 {x} {y}")
                    out = self.mix(out, self.node(None, f"Cast {m}"))
        self.emit(f"End {TY[self.ret]} {out}")


class Gen:
    def __init__(self, seed):
        self.r = random.Random(seed)
        self.helpers = []

    def program(self):
        r = self.r
        funcs = []
        for k in range(r.randrange(0, 4)):
            params = [r.choice(PARAMS) for _ in range(r.randrange(1, 5))]
            f = Fn(self, f"g{k}", params, r.choice(["i64", "f64"]))
            f.build()
            funcs.append(f)
            self.helpers.append((f.name, params, f.ret))
        main = Fn(self, None, [], "f64" if r.random() < 0.3 else "i64")
        main.build()
        out = ["cap DIVERGE",
               "proof 1 rule=region_decl target=0 lo=8 hi=8 witness=f64:plain",
               "proof 2 rule=region_decl target=1 lo=8 hi=8 witness=i64:plain",
               "proof 3 rule=region_decl target=2 lo=8 hi=8 witness=u8:plain"]
        for k, f in enumerate(funcs + [main]):
            name = f.name or "main"
            sig = ",".join(f.params) if f.params else "0"
            out += [f"export func {name} {k}",
                    f"proof auto rule=func_sig target={name} lo={len(f.params)} hi={sig} witness={f.ret}",
                    f"func_region_effect func={name} slots=0,1,2 pre=owned post=owned"]
        for f in funcs:
            out += [f"Func {TY[f.ret]} {f.name}"] + f.lines
        out += [f"$entry__ = Func {TY[main.ret]} main"] + main.lines + ["output $entry__"]
        return "\n".join(out) + "\n"


def compile_with(build, src, exe):
    """The exit of the first step that fails, with what it printed, else None."""
    data = src.encode()
    for tool in ("asm", "vfy", "x64"):
        p = subprocess.run([os.path.join(build, tool)], input=data, capture_output=True, timeout=60)
        if p.returncode != 0:
            return f"{tool} {p.returncode}: {(p.stderr or p.stdout)[:200]!r}"
        data = p.stdout
    with open(exe, "wb") as f:
        f.write(data)
    os.chmod(exe, 0o755)
    return None


def one(args):
    seed, ref, new, tmp = args
    src = Gen(seed).program()
    results = []
    for tag, build in (("ref", ref), ("new", new)):
        exe = os.path.join(tmp, f"{seed}.{tag}")
        err = compile_with(build, src, exe)
        if err:
            results.append(("build", err))
            continue
        try:
            p = subprocess.run([exe], capture_output=True, timeout=20)
            results.append((p.returncode, p.stdout))
        except subprocess.TimeoutExpired:
            results.append(("timeout", b""))
        os.remove(exe)
    if results[0] != results[1] or results[0][0] == "build":
        with open(f"fuzz-{seed}.rul", "w") as f:
            f.write(src)
        return seed, f"ref {results[0]} new {results[1]}"
    return seed, ("trap", results[0][0]) if results[0][0] != 0 else None


def main():
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    ref, new = os.path.abspath(sys.argv[1]), os.path.abspath(sys.argv[2])
    first = int(sys.argv[3]) if len(sys.argv) > 3 else 1
    count = int(sys.argv[4]) if len(sys.argv) > 4 else 500
    bad, traps = 0, {}
    with tempfile.TemporaryDirectory() as tmp, ThreadPoolExecutor(os.cpu_count()) as pool:
        for seed, res in pool.map(one, ((s, ref, new, tmp) for s in range(first, first + count))):
            if isinstance(res, str):
                bad += 1
                if bad <= 5:
                    print(f"seed {seed}: {res}"[:600])
            elif res:
                traps[res[1]] = traps.get(res[1], 0) + 1
    print(f"{count} programs, {bad} differences, ended by a trap: {traps or 'none'}")
    sys.exit(1 if bad else 0)


main()
