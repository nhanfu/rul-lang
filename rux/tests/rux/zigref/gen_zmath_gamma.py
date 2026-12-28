#!/usr/bin/env python3
"""Writes zigref/zmath_gamma.zig and ../zmath_gamma.rux: the tests of rux/zmath_gamma.rux (gamma64) against Zig 0.14's
std.math.gamma (f64) on run-time inputs. The expected values are bit patterns, compared with expect_eq.

Run: python3 rux/tests/rux/zigref/gen_zmath_gamma.py   (ZIG=path selects the compiler, default /usr/bin/zig0.14)
"""
import math
import random
import struct
from pathlib import Path
import gen_zmath as g

HERE = Path(__file__).resolve().parent
RUX_TEST = HERE.parent / "zmath_gamma.rux"
ZIG_FILE = HERE / "zmath_gamma.zig"


def bits_of(v):
    return struct.unpack("<Q", struct.pack("<d", v))[0]


def signed(b):
    return b - (1 << 64) if b >= (1 << 63) else b


def rux_int(v):
    if v == -(1 << 63):
        return "(0 - 9223372036854775807 - 1)"
    return f"(0 - {-v})" if v < 0 else str(v)


rng = random.Random(61)
VALUES = [float(i) for i in range(-5, 30)] + [rng.uniform(0.0, 25.0) for _ in range(250)] + \
    [rng.uniform(-25.0, 0.0) for _ in range(150)] + [rng.uniform(25.0, 175.0) for _ in range(120)] + \
    [rng.uniform(-200.0, -25.0) for _ in range(60)] + [rng.uniform(-1e-3, 1e-3) for _ in range(20)] + \
    [2.0 ** -55, -(2.0 ** -55), 1e-300, -1e-300, 0.5, -0.5, 1.5, -1.5, 2.5, -2.5, 0.003, 0.654, 0.959, 4.16, 9.73,
     17.6, -2.80, -7.74, -12.1, -200.5, -201.5, -202.5, 172.0, 172.5, 200.0, 201.0, 0.0, -0.0,
     float("inf"), float("-inf"), float("nan"), -float("nan"), 1e10, -1e10, -184.0, -184.5, -183.5, 21.5, 22.5, 23.0, 40.0]

CASES = []
for v in VALUES:
    b = bits_of(v)
    CASES.append((f"@as(i64, @bitCast(std.math.gamma(f64, rt(0x{b:016X}))))",
                  f"zm::gamma64({rux_int(signed(b))})"))


def zig_program():
    lines = [
        "// Reference of rux/zmath_gamma.rux: Zig 0.14's std.math.gamma (f64) on run-time inputs, one line each.",
        "// Written by rux/tests/rux/zigref/gen_zmath_gamma.py; do not edit by hand.",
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
        "# rux/zmath_gamma.rux against Zig 0.14's std.math.gamma (f64), on binary64 bit patterns. The expected values are",
        "# the output of zigref/zmath_gamma.zig, written by zigref/gen_zmath_gamma.py. NaN inputs are checked by bits too:",
        "# the NaN results of gamma64 are the same as Zig's on this machine.",
        "",
        "use rux.zmath_gamma as zm",
        "",
        'test "zmath_gamma" {',
    ]
    for (_, rux_call), got in zip(CASES, values):
        out.append(f"  expect_eq({rux_call}, {rux_int(signed(int(got) & ((1 << 64) - 1)))})")
    out += ["}", ""]
    RUX_TEST.write_text("\n".join(out))
    print(f"wrote {ZIG_FILE} and {RUX_TEST}: {len(CASES)} cases")


if __name__ == "__main__":
    main()
