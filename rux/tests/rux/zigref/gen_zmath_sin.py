#!/usr/bin/env python3
"""Writes zigref/zmath_sin.zig and ../zmath_sin.rux: the tests of rux/zmath_sin.rux (sin, cos, tan) against the
functions that Zig 0.14 calls for @sin, @cos and @tan at run time (compiler_rt). The expected values are bit patterns,
compared with expect_eq. The inputs of the reference go through rt(), so they are run-time values.

The inputs stay below 2^20 * pi/2, the range that rux/zmath_sin.rux covers. Non-finite arguments are checked by
zmath::is_nan (their NaN bits depend on the hardware).

Run: python3 rux/tests/rux/zigref/gen_zmath_sin.py   (ZIG=path selects the compiler, default /usr/bin/zig0.14)
"""
import math
import random
import struct
from pathlib import Path
import gen_zmath as g

HERE = Path(__file__).resolve().parent
RUX_TEST = HERE.parent / "zmath_sin.rux"  # the sin tests; cos and tan are in zmath_cos.rux and zmath_tan.rux
ZIG_FILE = HERE / "zmath_sin.zig"
LIMIT = 2.0 ** 20 * math.pi / 2


def bits_of(v):
    return struct.unpack("<Q", struct.pack("<d", v))[0]


def signed(b):
    return b - (1 << 64) if b >= (1 << 63) else b


def rux_int(v):
    if v == -(1 << 63):
        return "(0 - 9223372036854775807 - 1)"
    return f"(0 - {-v})" if v < 0 else str(v)


rng = random.Random(7)
VALUES = [rng.uniform(-LIMIT, LIMIT) for _ in range(900)]
VALUES += [rng.uniform(-8.0, 8.0) for _ in range(300)]
VALUES += [rng.uniform(-1e-3, 1e-3) for _ in range(40)]
VALUES += [k * math.pi / 2 for k in range(-40, 41)]
VALUES += [k * math.pi / 4 for k in range(-20, 21)]
VALUES += [math.pi / 4 + d for d in (-1e-12, 0.0, 1e-12)] + [-math.pi / 4 + d for d in (-1e-12, 0.0, 1e-12)]
VALUES += [2.0 ** -27, -(2.0 ** -27), 2.0 ** -26, 2.0 ** -30, 1e-300, -1e-300, 5e-324, -5e-324, 0.0, -0.0]
VALUES += [1.0, -1.0, 0.5, 0.6744, 0.6744 * 1.0000001, 1.5707963267948966, 3.141592653589793, 1e6, -1e6, LIMIT * 0.999]
VALUES = [v for v in VALUES if abs(v) < LIMIT]

FUNCS = [("sin", "@sin"), ("cos", "@cos"), ("tan", "@tan")]  # the Rux functions are sin64, cos64, tan64 (sin, cos and tan are names Rux reserves)
CASES = []  # (group, zig expression, rux call with the input bits, input bits)
for v in VALUES:
    b = bits_of(v)
    for name, zig in FUNCS:
        CASES.append((name, f"@as(i64, @bitCast({zig}(rt(0x{b:016X}))))", f"zm::{name}64({rux_int(signed(b))})"))


def zig_program():
    lines = [
        "// Reference of rux/zmath_sin.rux: the sin, cos and tan of Zig 0.14 on run-time inputs, one line each.",
        "// Written by rux/tests/rux/zigref/gen_zmath_sin.py; do not edit by hand.",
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
    for _, zig_expr, _ in CASES:
        lines.append(f"    out.print(\"{{d}}\\n\", .{{{zig_expr}}}) catch {{}};")
    lines += ["}", ""]
    return "\n".join(lines)


def main():
    src = zig_program()
    ZIG_FILE.write_text(src)
    values = g.run_zig(src)
    if len(values) != len(CASES):
        raise SystemExit(f"zig printed {len(values)} lines for {len(CASES)} cases")
    groups = {}
    for (group, _, rux_call), got in zip(CASES, values):
        bits = signed(int(got) & ((1 << 64) - 1))
        groups.setdefault(group, []).append(f"  expect_eq({rux_call}, {rux_int(bits)})")
    # one file per function, to stay under the line limit of rux/check_lines.sh
    for name in ("sin", "cos", "tan"):
        path = HERE.parent / f"zmath_{name}.rux"
        out = [
            f"# rux/zmath_sin.rux: {name}64 against the {name} of Zig 0.14 (compiler_rt), on binary64 bit patterns. The",
            "# expected values are the output of zigref/zmath_sin.zig, written by zigref/gen_zmath_sin.py. One test block",
            "# per function.",
            "",
            "use rux.zmath_sin as zm",
            "use rux.zmath as zmath",
            "",
            f'test "zmath_sin {name}" {{',
        ]
        out += groups[name]
        out += ["}", ""]
        if name == "sin":
            out += [
                'test "zmath_sin non-finite" {',
                "  expect_eq(zmath::is_nan(zm::sin64(0x7FF0000000000000)), 1)",
                "  expect_eq(zmath::is_nan(zm::cos64(0x7FF0000000000000)), 1)",
                "  expect_eq(zmath::is_nan(zm::tan64(0x7FF0000000000000)), 1)",
                "  expect_eq(zmath::is_nan(zm::sin64(0x7FF8000000000000)), 1)",
                "}",
                "",
            ]
        path.write_text("\n".join(out))
    print(f"wrote {ZIG_FILE} and {RUX_TEST}: {len(CASES)} cases")


if __name__ == "__main__":
    main()
