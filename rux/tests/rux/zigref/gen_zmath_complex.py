#!/usr/bin/env python3
"""Writes the reference program zigref/zmath_complex.zig (Zig 0.14's std.math.complex at f64, on run-time inputs) and the
tests rux/tests/rux/zmath_complex*.rux of rux/zmath_complex.rux against it. A complex result is two expectations (re, im),
each the function name_re / name_im of the Rux module; a real result is one expectation.

Run: python3 rux/tests/rux/zigref/gen_zmath_complex.py   (ZIG=path selects the compiler, default /usr/bin/zig0.14)
"""
import math
import random
import struct
from pathlib import Path
import gen_zmath as g

HERE = Path(__file__).resolve().parent
RUX = HERE.parents[2]
CHUNK = 1200


def f64bits(v):
    return struct.unpack("<Q", struct.pack("<d", v))[0]


def f64val(b):
    return struct.unpack("<d", struct.pack("<Q", b & 0xFFFFFFFFFFFFFFFF))[0]


rng = random.Random(141)
VALS = [0.0, -0.0, 1.0, -1.0, 2.0, -3.5, 1e-300, 1e300, float("inf"), float("-inf"), float("nan"), 5.0, 3.0, 7.0]
VALS += [710.0, 800.0, 1200.0, 1454.0, -800.0, -1000.0, 709.7, 0.5, 250.0]
VALS += [rng.uniform(-10, 10) for _ in range(20)] + [math.exp(rng.uniform(-20, 20)) * rng.choice((1, -1)) for _ in range(20)]
QUADS = [tuple(rng.choice(VALS) for _ in range(4)) for _ in range(160)]
QUADS += [(a, b, 3.0, -2.0) for a in VALS[:12] for b in VALS[:12]]
QUADS = [tuple(f64bits(v) for v in q) for q in QUADS]

# (zig expression on a and b, the Rux name, binary?) ; complex results have a _re and _im function, scalars one
COMPLEX_BIN = [("a.add(b)", "add"), ("a.sub(b)", "sub"), ("a.mul(b)", "mul"), ("a.div(b)", "div"), ("cmath.pow(a, b)", "pow")]
COMPLEX_UN = [("cmath.exp(a)", "exp"), ("cmath.sinh(a)", "sinh"), ("cmath.cosh(a)", "cosh"), ("cmath.tanh(a)", "tanh"), ("cmath.sin(a)", "sin"), ("cmath.cos(a)", "cos"), ("cmath.tan(a)", "tan"), ("cmath.sqrt(a)", "sqrt"), ("cmath.asin(a)", "asin"), ("cmath.acos(a)", "acos"), ("cmath.acosh(a)", "acosh"), ("cmath.asinh(a)", "asinh"), ("cmath.atan(a)", "atan"), ("cmath.atanh(a)", "atanh"), ("a.conjugate()", "conjugate"), ("a.neg()", "neg"), ("a.mulbyi()", "mulbyi"), ("a.reciprocal()", "reciprocal"),
              ("cmath.proj(a)", "proj"), ("cmath.conj(a)", "conj"), ("cmath.log(a)", "log")]
SCALAR_UN = [("a.magnitude()", "magnitude", "magnitude"), ("a.squaredMagnitude()", "squared_magnitude", "squaredMagnitude"),
             ("cmath.abs(a)", "abs", "abs"), ("cmath.arg(a)", "arg", "arg")]


def zig_program():
    out = ["// Reference of rux/zmath_complex.rux: Zig 0.14's std.math.complex at f64, one line per output.",
           "// Written by rux/tests/rux/zigref/gen_zmath_complex.py; do not edit by hand.",
           "const std = @import(\"std\");", "const cmath = std.math.complex;", "const C = cmath.Complex(f64);", "",
           "fn rt(b: u64) f64 {", "    var v: f64 = @bitCast(b);", "    std.mem.doNotOptimizeAway(&v);", "    return v;", "}", "",
           "pub fn main() void {", "    @setEvalBranchQuota(100000);", "    const out = std.io.getStdOut().writer();"]
    for q in QUADS:
        ar, ai, br, bi = q
        pre = (f"    {{ const a = C.init(rt(0x{ar:016X}), rt(0x{ai:016X})); "
               f"const b = C.init(rt(0x{br:016X}), rt(0x{bi:016X})); ")
        for expr, _ in COMPLEX_BIN:
            out.append(pre + f"const r = {expr}; out.print(\"{{d}}\\n{{d}}\\n\", .{{@as(u64, @bitCast(r.re)), @as(u64, @bitCast(r.im))}}) catch {{}}; }}")
        for expr, _ in COMPLEX_UN:
            out.append(pre + f"_ = b; const r = {expr}; out.print(\"{{d}}\\n{{d}}\\n\", .{{@as(u64, @bitCast(r.re)), @as(u64, @bitCast(r.im))}}) catch {{}}; }}")
        for expr, _, _ in SCALAR_UN:
            out.append(pre + f"_ = b; const r = {expr}; out.print(\"{{d}}\\n\", .{{@as(u64, @bitCast(r))}}) catch {{}}; }}")
    return "\n".join(out + ["}", ""])


def is_nan(r):
    return (r & 0x7FF0000000000000) == 0x7FF0000000000000 and (r & 0xFFFFFFFFFFFFF) != 0


def hx(v):
    return f"0x{v:016X}"


def items_for(q):
    ar, ai, br, bi = q
    a = f"{hx(ar)}, {hx(ai)}"
    b = f"{hx(br)}, {hx(bi)}"
    return a, b


def build_items():
    """Expectation list in the order of the Zig program: (call, is_nan_allowed, rux function-name tag)."""
    items = []
    for q in QUADS:
        a, b = items_for(q)
        for _, name in COMPLEX_BIN:
            items.append((f"cx::{name}_re({a}, {b})", True))
            items.append((f"cx::{name}_im({a}, {b})", True))
        for _, name in COMPLEX_UN:
            items.append((f"cx::{name}_re({a})", True))
            items.append((f"cx::{name}_im({a})", True))
        for _, name, _ in SCALAR_UN:
            items.append((f"cx::{name}({a})", True))
    return items


def main():
    src = zig_program()
    (HERE / "zmath_complex.zig").write_text(src)
    got = [int(x) for x in g.run_zig(src)]
    items = build_items()
    assert len(got) == len(items), (len(got), len(items))
    expectations = [(call, r) for (call, _), r in zip(items, got)]
    chunks = [expectations[i:i + CHUNK] for i in range(0, len(expectations), CHUNK)]
    for idx, chunk in enumerate(chunks):
        fname = "zmath_complex" if len(chunks) == 1 else f"zmath_complex_{idx + 1}"
        out = ["# rux/zmath_complex.rux: std.math.complex at binary64 against Zig 0.14's std.math.complex, on binary64 bit",
               "# patterns. The expected values are the output of zigref/zmath_complex.zig, written by",
               "# zigref/gen_zmath_complex.py. A NaN result is checked by zmath::is_nan (its bits depend on the hardware).", "",
               "use rux.zmath as zm", "use rux.zmath_complex as cx", "", f'test "{fname}" {{']
        for call, r in chunk:
            if is_nan(r):
                out.append(f"  expect_eq(zm::is_nan({call}), 1)")
            else:
                out.append(f"  expect_eq({call}, {r - (1 << 64) if r >= (1 << 63) else r})")
        out += ["}", ""]
        (HERE.parent / f"{fname}.rux").write_text("\n".join(out))
    print("wrote", len(expectations), "expectations in", len(chunks), "file(s)")


if __name__ == "__main__":
    main()
