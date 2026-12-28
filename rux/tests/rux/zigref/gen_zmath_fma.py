#!/usr/bin/env python3
"""Writes zigref/zmath_fma.zig and ../zmath_fma.rux: the tests of rux/zmath_fma.rux (fma64) against Zig 0.14's
@mulAdd (f64) on run-time inputs. The expected values are bit patterns, compared with expect_eq.

The inputs cover the exponent range, cancellations (c close to -a * b) and the rounding of halves. Run:
python3 rux/tests/rux/zigref/gen_zmath_fma.py   (ZIG=path selects the compiler, default /usr/bin/zig0.14)
"""
import random
import struct
from pathlib import Path
import gen_zmath as g

HERE = Path(__file__).resolve().parent
ZIG_FILE = HERE / "zmath_fma.zig"


def bits_of(v):
    return struct.unpack("<Q", struct.pack("<d", v))[0]


def float_of(b):
    return struct.unpack("<d", struct.pack("<Q", b))[0]


def signed(b):
    return b - (1 << 64) if b >= (1 << 63) else b


def rux_int(v):
    if v == -(1 << 63):
        return "(0 - 9223372036854775807 - 1)"
    return f"(0 - {-v})" if v < 0 else str(v)


rng = random.Random(41)


def rand_finite(lo_exp, hi_exp):
    e = rng.randint(lo_exp, hi_exp)
    m = rng.getrandbits(52) | (1 << 52)
    b = (rng.getrandbits(1) << 63) | ((e + 1023) << 52) | (m & ((1 << 52) - 1))
    return b


TRIPLES = []
for _ in range(1200):
    TRIPLES.append((rand_finite(-30, 30), rand_finite(-30, 30), rand_finite(-30, 30)))
for _ in range(400):
    TRIPLES.append((rand_finite(-500, 500), rand_finite(-500, 500), rand_finite(-500, 500)))
for _ in range(400):
    TRIPLES.append((rand_finite(-1074 // 2 - 10, -400), rand_finite(-40, 40), rand_finite(-1074 // 2 - 10, -400)))
# cancellations: c = -round(a * b) plus a few ulps
for _ in range(400):
    a, b = rand_finite(-20, 20), rand_finite(-20, 20)
    p = float_of(a) * float_of(b)
    pb = bits_of(p)
    d = rng.randint(-3, 3)
    c = (pb ^ (1 << 63)) + d
    if (c & ((1 << 63) - 1)) == 0 or ((c >> 52) & 2047) == 0 or ((c >> 52) & 2047) == 2047:
        continue
    TRIPLES.append((a, b, c))
# specials and subnormal edges
SPECIAL = [0.0, -0.0, 1.0, -1.0, 2.0, 0.5, 5e-324, -5e-324, 2.2250738585072014e-308, 1.7976931348623157e308,
           float("inf"), float("-inf"), float("nan"), 3.0, 0.1, 0.3]
for x in SPECIAL:
    for y in SPECIAL[:8]:
        TRIPLES.append((bits_of(x), bits_of(y), bits_of(0.1)))
        TRIPLES.append((bits_of(0.1), bits_of(y), bits_of(x)))
TRIPLES = [t for t in TRIPLES]

CASES = []
for a, b, c in TRIPLES:
    CASES.append((f"@as(i64, @bitCast(@mulAdd(f64, rt(0x{a:016X}), rt(0x{b:016X}), rt(0x{c:016X}))))",
                  f"zm::fma64({rux_int(signed(a))}, {rux_int(signed(b))}, {rux_int(signed(c))})"))


def zig_program():
    lines = [
        "// Reference of rux/zmath_fma.rux: Zig 0.14's @mulAdd (f64) on run-time inputs, one line each.",
        "// Written by rux/tests/rux/zigref/gen_zmath_fma.py; do not edit by hand.",
        "const std = @import(\"std\");",
        "",
        "fn rt(b: u64) f64 {",
        "    var v: f64 = @bitCast(b);",
        "    std.mem.doNotOptimizeAway(&v);",
        "    return v;",
        "}",
        "",
        "pub fn main() void {",
        "    @setEvalBranchQuota(100000);",
        "    const out = std.io.getStdOut().writer();",
    ]
    for zig_expr, _ in CASES:
        lines.append(f"    out.print(\"{{d}}\\n\", .{{{zig_expr}}}) catch {{}};")
    lines += ["}", ""]
    return "\n".join(lines)


def main():
    src = zig_program()
    ZIG_FILE.write_text(src)
    values = g.run_zig(src)
    if len(values) != len(CASES):
        raise SystemExit(f"zig printed {len(values)} lines for {len(CASES)} cases")
    parts = [list(range(i, min(i + 1500, len(CASES)))) for i in range(0, len(CASES), 1500)]
    for k, idxs in enumerate(parts):
        path = HERE.parent / ("zmath_fma.rux" if k == 0 else f"zmath_fma_{k + 1}.rux")
        out = [
            "# rux/zmath_fma.rux against Zig 0.14's @mulAdd (f64), on binary64 bit patterns. The expected values are the",
            "# output of zigref/zmath_fma.zig, written by zigref/gen_zmath_fma.py.",
            "",
            "use rux.zmath_fma as zm",
            "",
            'test "zmath_fma" {',
        ]
        for i in idxs:
            _, rux_call = CASES[i]
            out.append(f"  expect_eq({rux_call}, {rux_int(signed(int(values[i]) & ((1 << 64) - 1)))})")
        out += ["}", ""]
        path.write_text("\n".join(out))
    print(f"wrote {ZIG_FILE} and {len(parts)} test file(s): {len(CASES)} cases")


if __name__ == "__main__":
    main()
