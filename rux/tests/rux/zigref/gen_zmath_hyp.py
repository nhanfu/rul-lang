#!/usr/bin/env python3
"""Writes zigref/zmath_hyp.zig and ../zmath_hyp.rux: the tests of rux/zmath_hyp.rux against Zig 0.14's std.math
(sinh, cosh, asinh, acosh). expo2 is not public in Zig 0.14: the large arguments of sinh and cosh check it on run-time inputs. The expected values are bit patterns, compared with expect_eq.

Run: python3 rux/tests/rux/zigref/gen_zmath_hyp.py   (ZIG=path selects the compiler, default /usr/bin/zig0.14)
"""
import math
import random
import struct
from pathlib import Path
import gen_zmath as g

HERE = Path(__file__).resolve().parent
RUX_TEST = HERE.parent / "zmath_hyp.rux"
ZIG_FILE = HERE / "zmath_hyp.zig"


def bits_of(v):
    return struct.unpack("<Q", struct.pack("<d", v))[0]


def signed(b):
    return b - (1 << 64) if b >= (1 << 63) else b


def rux_int(v):
    if v == -(1 << 63):
        return "(0 - 9223372036854775807 - 1)"
    return f"(0 - {-v})" if v < 0 else str(v)


rng = random.Random(11)
SMALL = [rng.uniform(-1e-3, 1e-3) for _ in range(40)] + [rng.uniform(-1.0, 1.0) for _ in range(120)]
MID = [rng.uniform(-40.0, 40.0) for _ in range(120)] + [rng.uniform(-709.0, 709.0) for _ in range(120)]
BIG = [rng.uniform(-745.0, 745.0) for _ in range(60)] + [2.0 ** -27, -(2.0 ** -27), 2.0 ** -26, 2.0 ** -30, 5e-324,
    -5e-324, 1e-300, 0.0, -0.0, 1.0, -1.0, 0.5, 0.6931471805599453, 709.78, 709.79, 710.0, -710.0, 1e300, -1e300]
ANY = SMALL + MID + BIG
GE1 = [1.0, 1.0 + 2.0 ** -52, 1.5, 2.0, 1.0000001, 1e-5 + 1.0] + [1.0 + rng.uniform(0.0, 3.0) for _ in range(90)] + \
    [1.0 + rng.uniform(0.0, 1e6) for _ in range(40)] + [rng.uniform(1.0, 1e300) for _ in range(40)] + [1.7976931348623157e308]

FUNCS = [
    ("sinh", "std.math.sinh", "zm::sinh64", ANY),
    ("cosh", "std.math.cosh", "zm::cosh64", ANY),
    ("asinh", "std.math.asinh", "zm::asinh64", ANY),
    ("acosh", "std.math.acosh", "zm::acosh64", GE1),
]
CASES = []  # (group, zig expression, rux call)
for name, zig, rux, values in FUNCS:
    for v in values:
        b = bits_of(v)
        CASES.append((name, f"@as(i64, @bitCast({zig}(rt(0x{b:016X}))))", f"{rux}({rux_int(signed(b))})"))


def zig_program():
    lines = [
        "// Reference of rux/zmath_hyp.rux: Zig 0.14's std.math on run-time inputs, one line each.",
        "// Written by rux/tests/rux/zigref/gen_zmath_hyp.py; do not edit by hand.",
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
        groups.setdefault(group, []).append(f"  expect_eq({rux_call.replace('zm::', 'zm::')}, {rux_int(bits)})")
    # one file for the functions of the lines, one for the others: each under the line limit of rux/check_lines.sh
    parts = [(RUX_TEST, ["sinh", "cosh"]), (HERE.parent / "zmath_hyp_inv.rux", ["asinh", "acosh"])]
    for path, names in parts:
        out = [
            f"# rux/zmath_hyp.rux against Zig 0.14's std.math ({', '.join(names)}), on binary64 bit patterns. The expected",
            "# values are the output of zigref/zmath_hyp.zig, written by zigref/gen_zmath_hyp.py. One test block per function.",
            "",
            "use rux.zmath_hyp as zm",
            "",
        ]
        for name in names:
            out.append(f'test "zmath_hyp {name}" {{')
            out += groups[name]
            out += ["}", ""]
        path.write_text("\n".join(out))
    print(f"wrote {ZIG_FILE} and {RUX_TEST}: {len(CASES)} cases")


if __name__ == "__main__":
    main()
