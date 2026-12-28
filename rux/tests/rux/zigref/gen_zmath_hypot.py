#!/usr/bin/env python3
"""Writes zigref/zmath_hypot.zig and ../zmath_hypot.rux: the tests of rux/zmath_hypot.rux against Zig 0.14's
std.math.hypot (f64) on run-time inputs. The expected values are bit patterns, compared with expect_eq.

Run: python3 rux/tests/rux/zigref/gen_zmath_hypot.py   (ZIG=path selects the compiler, default /usr/bin/zig0.14)
"""
import random
import struct
from pathlib import Path
import gen_zmath as g

HERE = Path(__file__).resolve().parent
RUX_TEST = HERE.parent / "zmath_hypot.rux"
ZIG_FILE = HERE / "zmath_hypot.zig"


def bits_of(v):
    return struct.unpack("<Q", struct.pack("<d", v))[0]


def signed(b):
    return b - (1 << 64) if b >= (1 << 63) else b


def rux_int(v):
    if v == -(1 << 63):
        return "(0 - 9223372036854775807 - 1)"
    return f"(0 - {-v})" if v < 0 else str(v)


rng = random.Random(53)
PAIRS = []
for _ in range(400):
    PAIRS.append((rng.uniform(-10, 10), rng.uniform(-10, 10)))
for _ in range(200):
    PAIRS.append((rng.uniform(-1e6, 1e6), rng.uniform(-1e6, 1e6)))
for _ in range(120):
    e = rng.uniform(-300, 300)
    PAIRS.append((10 ** e * rng.uniform(0.5, 2), 10 ** (e + rng.uniform(-30, 0)) * rng.uniform(0.5, 2)))
for _ in range(60):
    PAIRS.append((rng.uniform(1e-310, 1e-300), rng.uniform(1e-310, 1e-300)))
for _ in range(40):
    PAIRS.append((rng.uniform(1e300, 1.7e308), rng.uniform(1e300, 1.7e308)))
PAIRS += [(0.0, -1.2), (1.2, 0.0), (0.0, 0.0), (-0.0, -0.0), (3.0, 4.0), (5e-324, 5e-324), (1.7976931348623157e308, 1.7976931348623157e308),
          (float("inf"), float("nan")), (float("nan"), 2.0), (float("-inf"), 1.0), (1e-200, 1e-200), (0.2, -0.34)]

CASES = []
for x, y in PAIRS:
    bx, by = bits_of(x), bits_of(y)
    CASES.append((f"@as(i64, @bitCast(std.math.hypot(rt(0x{bx:016X}), rt(0x{by:016X}))))",
                  f"zm::hypot64({rux_int(signed(bx))}, {rux_int(signed(by))})"))


def zig_program():
    lines = [
        "// Reference of rux/zmath_hypot.rux: Zig 0.14's std.math.hypot (f64) on run-time inputs, one line each.",
        "// Written by rux/tests/rux/zigref/gen_zmath_hypot.py; do not edit by hand.",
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
    out = [
        "# rux/zmath_hypot.rux against Zig 0.14's std.math.hypot (f64), on binary64 bit patterns. The expected values are",
        "# the output of zigref/zmath_hypot.zig, written by zigref/gen_zmath_hypot.py.",
        "",
        "use rux.zmath_hypot as zm",
        "",
        'test "zmath_hypot" {',
    ]
    for (_, rux_call), got in zip(CASES, values):
        out.append(f"  expect_eq({rux_call}, {rux_int(signed(int(got) & ((1 << 64) - 1)))})")
    out += ["}", ""]
    RUX_TEST.write_text("\n".join(out))
    print(f"wrote {ZIG_FILE} and {RUX_TEST}: {len(CASES)} cases")


if __name__ == "__main__":
    main()
