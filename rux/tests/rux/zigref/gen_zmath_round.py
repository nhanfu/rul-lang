#!/usr/bin/env python3
"""Writes zigref/zmath_round.zig and ../zmath_round.rux: the tests of rux/zmath_round.rux against Zig 0.14's @round
(compiler_rt) on run-time inputs. The expected values are bit patterns, compared with expect_eq.

Run: python3 rux/tests/rux/zigref/gen_zmath_round.py   (ZIG=path selects the compiler, default /usr/bin/zig0.14)
"""
import random
import struct
from pathlib import Path
import gen_zmath as g

HERE = Path(__file__).resolve().parent
RUX_TEST = HERE.parent / "zmath_round.rux"
ZIG_FILE = HERE / "zmath_round.zig"


def bits_of(v):
    return struct.unpack("<Q", struct.pack("<d", v))[0]


def signed(b):
    return b - (1 << 64) if b >= (1 << 63) else b


def rux_int(v):
    if v == -(1 << 63):
        return "(0 - 9223372036854775807 - 1)"
    return f"(0 - {-v})" if v < 0 else str(v)


rng = random.Random(31)
ROUND_IN = [rng.uniform(-1e6, 1e6) for _ in range(300)] + [rng.uniform(-4.0, 4.0) for _ in range(120)] + \
    [k + 0.5 for k in range(-20, 20)] + [k - 0.5 for k in range(-20, 20)] + [0.49999999999999994, -0.49999999999999994,
    0.5, -0.5, 1.5, -1.5, 2.5, -2.5, 4503599627370495.5, 4503599627370496.0, 2.0 ** 52 + 1, 1e300, -1e300, 0.0, -0.0,
    1e-300, -1e-300, 5e-324, float("inf"), float("-inf")]

ROUND_CASES = []
for v in ROUND_IN:
    b = bits_of(v)
    ROUND_CASES.append((f"@as(i64, @bitCast(@round(rt(0x{b:016X}))))", f"zm::round64({rux_int(signed(b))})"))


def zig_program():
    lines = [
        "// Reference of rux/zmath_round.rux: Zig 0.14's @round on run-time inputs, one line each.",
        "// Written by rux/tests/rux/zigref/gen_zmath_round.py; do not edit by hand.",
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
    for zig_expr, _ in ROUND_CASES:
        lines.append(f"    out.print(\"{{d}}\\n\", .{{{zig_expr}}}) catch {{}};")
    lines += ["}", ""]
    return "\n".join(lines)


def main():
    src = zig_program()
    ZIG_FILE.write_text(src)
    values = g.run_zig(src)
    total = len(ROUND_CASES)
    if len(values) != total:
        raise SystemExit(f"zig printed {len(values)} lines for {total} cases")
    out = [
        "# rux/zmath_round.rux against Zig 0.14's @round (compiler_rt), on binary64 bit patterns. The expected values are",
        "# the output of zigref/zmath_round.zig, written by zigref/gen_zmath_round.py.",
        "",
        "use rux.zmath_round as zm",
        "",
        'test "zmath_round" {',
    ]
    for (_, rux_call), got in zip(ROUND_CASES, values):
        out.append(f"  expect_eq({rux_call}, {rux_int(signed(int(got) & ((1 << 64) - 1)))})")
    out += ["}", ""]
    RUX_TEST.write_text("\n".join(out))
    print(f"wrote {ZIG_FILE} and {RUX_TEST}: {total} cases")


if __name__ == "__main__":
    main()
