#!/usr/bin/env python3
"""Writes zigref/zmath_sin_large.zig and ../zmath_sin_large.rux: rux/zmath_sin.rux (sin64, cos64, tan64) against Zig
0.14's @sin, @cos and @tan on the large arguments, 2^20 * pi/2 <= |x| (the case that rux/zmath_big.rux, compiler_rt's
rem_pio2_large, reduces). The expected values are bit patterns, compared with expect_eq; the inputs go through rt(), so
they are run-time values. Infinite and NaN arguments are left out (their NaN bits depend on the hardware).

Run: python3 rux/tests/rux/zigref/gen_zmath_sin_large.py   (ZIG=path selects the compiler, default /usr/bin/zig0.14)
"""
import math
import random
import struct
from pathlib import Path
import gen_zmath as g

HERE = Path(__file__).resolve().parent
RUX_TEST = HERE.parent / "zmath_sin_large.rux"
ZIG_FILE = HERE / "zmath_sin_large.zig"
LOW = 2.0 ** 20 * math.pi / 2


def bits_of(v):
    return struct.unpack("<Q", struct.pack("<d", v))[0]


def signed(b):
    return b - (1 << 64) if b >= (1 << 63) else b


def rux_int(v):
    if v == -(1 << 63):
        return "(0 - 9223372036854775807 - 1)"
    return f"(0 - {-v})" if v < 0 else str(v)


rng = random.Random(11)
VALUES = [LOW, -LOW, LOW * 1.0000001, -LOW * 1.0000001, 1e6 * math.pi, 1e9, -1e9, 1e15, -1e15, 2.0 ** 60,
          2.0 ** 100, -(2.0 ** 100), 1e18, 1e22, 1e100, -1e200, 1.7e308, -1.7e308, 1e300, 2.0 ** 1023]
VALUES += [math.exp(rng.uniform(math.log(LOW), math.log(1e300))) * rng.choice((1, -1)) for _ in range(500)]
VALUES += [rng.uniform(LOW, 1e7) * rng.choice((1, -1)) for _ in range(200)]
VALUES += [k * math.pi / 2 * 2.0 ** 20 for k in range(1, 6)]  # near multiples of pi/2 at the boundary
FUNCS = [("sin", "@sin"), ("cos", "@cos"), ("tan", "@tan")]
CASES = []
for v in VALUES:
    b = bits_of(v)
    for name, zig in FUNCS:
        CASES.append((f"@as(i64, @bitCast({zig}(rt(0x{b:016X}))))", f"zm::{name}64({rux_int(signed(b))})"))


def zig_program():
    lines = [
        "// Reference of rux/zmath_sin_large.rux: Zig 0.14's sin, cos and tan on large run-time inputs, one line each.",
        "// Written by rux/tests/rux/zigref/gen_zmath_sin_large.py; do not edit by hand.",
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


CHUNK = 1000  # cases per file: each file stays under the 2000-line limit


def main():
    src = zig_program()
    ZIG_FILE.write_text(src)
    values = g.run_zig(src)
    if len(values) != len(CASES):
        raise SystemExit(f"zig printed {len(values)} lines for {len(CASES)} cases")
    pairs = list(zip(CASES, values))
    for part, start in enumerate(range(0, len(pairs), CHUNK)):
        name = "zmath_sin_large.rux" if part == 0 else f"zmath_sin_large_{part + 1}.rux"
        block = pairs[start:start + CHUNK]
        out = [
            "# rux/zmath_sin.rux on the large arguments (2^20 * pi/2 <= |x|) against Zig 0.14's @sin, @cos and @tan, on",
            "# binary64 bit patterns. The expected values are the output of zigref/zmath_sin_large.zig, written by",
            "# zigref/gen_zmath_sin_large.py.",
            "",
            "use rux.zmath_sin as zm",
            "",
            f'test "zmath_sin_large{"" if part == 0 else "_" + str(part + 1)}" {{',
        ]
        for (_, rux_call), got in block:
            out.append(f"  expect_eq({rux_call}, {rux_int(signed(int(got) & ((1 << 64) - 1)))})")
        out += ["}", ""]
        (HERE.parent / name).write_text("\n".join(out))
    print(f"wrote {ZIG_FILE} and {len(pairs)} cases in {-(-len(pairs) // CHUNK)} files")


if __name__ == "__main__":
    main()
