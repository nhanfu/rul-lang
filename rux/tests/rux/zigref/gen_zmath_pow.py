#!/usr/bin/env python3
"""Writes zigref/zmath_pow.zig and ../zmath_pow.rux: the tests of rux/zmath_pow.rux against Zig 0.14's std.math.pow
(f64) on run-time inputs. The expected values are bit patterns, compared with expect_eq.

Run: python3 rux/tests/rux/zigref/gen_zmath_pow.py   (ZIG=path selects the compiler, default /usr/bin/zig0.14)
"""
import math
import random
import struct
from pathlib import Path
import gen_zmath as g

HERE = Path(__file__).resolve().parent
RUX_TEST = HERE.parent / "zmath_pow.rux"
ZIG_FILE = HERE / "zmath_pow.zig"


def bits_of(v):
    return struct.unpack("<Q", struct.pack("<d", v))[0]


def signed(b):
    return b - (1 << 64) if b >= (1 << 63) else b


def rux_int(v):
    if v == -(1 << 63):
        return "(0 - 9223372036854775807 - 1)"
    return f"(0 - {-v})" if v < 0 else str(v)


rng = random.Random(23)
BASES = [rng.uniform(0.01, 10.0) for _ in range(40)] + [rng.uniform(-10.0, 10.0) for _ in range(30)] + \
    [rng.uniform(1e-300, 1e300) for _ in range(10)] + [0.0, -0.0, 1.0, -1.0, 2.0, -2.0, 0.5, 10.0, 1e-8,
    float("inf"), float("-inf"), float("nan"), 2.0 ** -1074, 1.7976931348623157e308, 0.999999, 1.000001]
EXPS = [rng.uniform(-8.0, 8.0) for _ in range(25)] + [rng.uniform(-1100.0, 1100.0) for _ in range(6)] + \
    [0.0, -0.0, 1.0, -1.0, 2.0, -2.0, 3.0, -3.0, 0.5, -0.5, 1.5, -1.5, 2.5, 0.25, 0.75, 1e18, -1e18, 2.0 ** 53, 2.0 ** 60 + 0.0,
     float("inf"), float("-inf"), float("nan"), 7.0, 8.0, 1023.0, 1024.0, -1074.0, 1e300]
CASES = []  # (zig expression, rux call)
for x in BASES:
    for y in EXPS:
        bx, by = bits_of(x), bits_of(y)
        CASES.append((f"@as(i64, @bitCast(std.math.pow(f64, rt(0x{bx:016X}), rt(0x{by:016X}))))",
                      f"zm::pow64({rux_int(signed(bx))}, {rux_int(signed(by))})"))


def zig_program():
    lines = [
        "// Reference of rux/zmath_pow.rux: Zig 0.14's std.math.pow (f64) on run-time inputs, one line each.",
        "// Written by rux/tests/rux/zigref/gen_zmath_pow.py; do not edit by hand.",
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
    body = []
    for (_, rux_call), got in zip(CASES, values):
        bits = signed(int(got) & ((1 << 64) - 1))
        body.append(f"  expect_eq({rux_call}, {rux_int(bits)})")
    # the cases split in parts of at most 1500 lines, under the line limit of rux/check_lines.sh
    parts = [body[i:i + 1500] for i in range(0, len(body), 1500)]
    for k, part in enumerate(parts):
        path = RUX_TEST if k == 0 else HERE.parent / f"zmath_pow_{k + 1}.rux"
        out = [
            "# rux/zmath_pow.rux against Zig 0.14's std.math.pow (f64), on binary64 bit patterns. The expected values are",
            "# the output of zigref/zmath_pow.zig, written by zigref/gen_zmath_pow.py.",
            "",
            "use rux.zmath_pow as zm",
            "",
            'test "zmath_pow" {',
        ] + part + ["}", ""]
        path.write_text("\n".join(out))
    print(f"wrote {ZIG_FILE} and {len(parts)} test file(s): {len(CASES)} cases")


if __name__ == "__main__":
    main()
