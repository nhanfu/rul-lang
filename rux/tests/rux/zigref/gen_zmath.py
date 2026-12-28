#!/usr/bin/env python3
"""Writes the reference program zigref/zmath.zig and the tests ../zmath.rux of rux/zmath.rux.

The inputs are binary64 bit patterns (u64). Each case calls the Zig 0.14 function on the same bits; its output
is printed as an i64 (the bits of the result, or 0/1 for a predicate), and that printed value is the expected
value of the Rux test. Results of Zig's undefined cases are not tested (frexp's exponent of a NaN).

Run: python3 rux/tests/rux/zigref/gen_zmath.py   (ZIG=path selects the compiler, default /usr/bin/zig0.14)
"""
import os
import subprocess
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
RUX_TEST = HERE.parent / "zmath.rux"
ZIG_FILE = HERE / "zmath.zig"
ZIG = os.environ.get("ZIG", "/usr/bin/zig0.14")

# binary64 bit patterns: zeros, ones, subnormals, the normal limits, infinities, NaNs (quiet and signalling)
BITS = [
    0x0000000000000000, 0x8000000000000000, 0x3FF0000000000000, 0xBFF0000000000000,
    0x4004000000000000, 0xC00E000000000000, 0x0000000000000001, 0x8000000000000001,
    0x000FFFFFFFFFFFFF, 0x0010000000000000, 0x7FEFFFFFFFFFFFFF, 0xFFEFFFFFFFFFFFFF,
    0x7FF0000000000000, 0xFFF0000000000000, 0x7FF8000000000000, 0xFFF8000000000000,
    0x7FF0000000000001, 0x3FE0000000000000, 0x3FD5555555555555, 0x4130000000000000,
    0x4330000000000000, 0x433FFFFFFFFFFFFF, 0x0008000000000000, 0x3FF8000000000000,
    0x7FE0000000000000, 0x3C90000000000000, 0x40C3880000000000, 0xC0C3880000000000,
    0x4080000000000000, 0x000000000000FFFF, 0x0000000100000000,
]
FINITE = [b for b in BITS if (b & 0x7FFFFFFFFFFFFFFF) < 0x7FF0000000000000]
SMALL = [0x3FF0000000000000, 0xBFF0000000000000, 0x4004000000000000, 0x0000000000000001,
         0x0010000000000000, 0x7FF8000000000000, 0x7FF0000000000000, 0x0000000000000000,
         0x8000000000000000, 0x3FE0000000000000, 0x7FEFFFFFFFFFFFFF, 0x3C90000000000000]
EXPS = [0, 1, -1, 3, -3, 52, -52, 1022, -1022, 1023, -1023, 1074, -1074, 1100, -1100, 2100, -2100]

CASES = []  # (group, rux_call, zig_expr)


def add(group, rux_call, zig_expr):
    CASES.append((group, rux_call, zig_expr))


def signed(b):
    return b - (1 << 64) if b >= (1 << 63) else b


def rux_bits(b):
    v = signed(b)
    if v < 0:
        return f"(0 - {-v})" if v != -(1 << 63) else "(0 - 9223372036854775807 - 1)"
    return str(v)


def zig_bits(b):
    return f"@as(f64, @bitCast(@as(u64, 0x{b:016X})))"


ZM = "zm::"
for b in BITS:
    for name, zig in [("is_nan", "std.math.isNan"), ("is_signal_nan", "std.math.isSignalNan"),
                      ("is_inf", "std.math.isInf"), ("is_finite", "std.math.isFinite"),
                      ("is_normal", "std.math.isNormal"), ("is_positive_zero", "std.math.isPositiveZero"),
                      ("is_negative_zero", "std.math.isNegativeZero"), ("signbit", "std.math.signbit")]:
        add(name, f"{ZM}{name}({rux_bits(b)})", f"@as(i64, @intFromBool({zig}({zig_bits(b)})))")
    add("copysign_same", f"{ZM}copysign({rux_bits(b)}, {rux_bits(b)})",
        f"@as(i64, @bitCast(std.math.copysign({zig_bits(b)}, {zig_bits(b)})))")
    add("ilogb", f"{ZM}ilogb({rux_bits(b)})", f"@as(i64, std.math.ilogb({zig_bits(b)}))")
    add("frexp_significand", f"{ZM}frexp_significand({rux_bits(b)})",
        f"@as(i64, @bitCast(std.math.frexp({zig_bits(b)}).significand))")
    if b not in (0x7FF8000000000000, 0xFFF8000000000000, 0x7FF0000000000001):
        add("frexp_exponent", f"{ZM}frexp_exponent({rux_bits(b)})",
            f"@as(i64, std.math.frexp({zig_bits(b)}).exponent)")
    if b in FINITE:
        add("modf_ipart", f"{ZM}modf_ipart({rux_bits(b)})",
            f"@as(i64, @bitCast(std.math.modf({zig_bits(b)}).ipart))")
        add("modf_fpart", f"{ZM}modf_fpart({rux_bits(b)})",
            f"@as(i64, @bitCast(std.math.modf({zig_bits(b)}).fpart))")

for a in SMALL:
    for b in SMALL:
        add("copysign", f"{ZM}copysign({rux_bits(a)}, {rux_bits(b)})",
            f"@as(i64, @bitCast(std.math.copysign({zig_bits(a)}, {zig_bits(b)})))")
        add("nextafter", f"{ZM}nextafter({rux_bits(a)}, {rux_bits(b)})",
            f"@as(i64, @bitCast(std.math.nextAfter(f64, {zig_bits(a)}, {zig_bits(b)})))")

for b in FINITE:
    for n in EXPS:
        add("ldexp", f"{ZM}ldexp({rux_bits(b)}, {rux_bits(n)})",
            f"@as(i64, @bitCast(std.math.ldexp({zig_bits(b)}, @as(i32, {n}))))")
for b in BITS:
    for n in [0, 1, -1, 1023]:
        add("ldexp", f"{ZM}ldexp({rux_bits(b)}, {rux_bits(n)})",
            f"@as(i64, @bitCast(std.math.ldexp({zig_bits(b)}, @as(i32, {n}))))")


import struct as _struct

EXTRA_FLOATS = [1e-300, -1e-300, 1e-10, -1e-10, 2.0 ** -30, -(2.0 ** -30), 0.3, -0.3, 0.25, -0.25, 0.5, -0.5,
                0.7, -0.7, 1.0, 2.0, 10.0, -10.0, 100.0, -100.0, 700.0, -700.0, 709.0, 710.0, -40.0, -745.0,
                -746.0, 1e-7, 3.14159, -3.14159, 1e300, 0.001, -0.001, 0.6931471805599453, -0.6931471805599453,
                1.5, -1.5, 0.1, -0.1, 0.0009765625, -0.0009765625, 1e-16, 37.0, -37.0]


def bits_of(v):
    return _struct.unpack("<Q", _struct.pack("<d", v))[0]


UNARY_INPUTS = sorted(set(BITS + [bits_of(v) for v in EXTRA_FLOATS]))
for b in UNARY_INPUTS:
    add("log1p", f"{ZM}log1p({rux_bits(b)})", f"@as(i64, @bitCast(std.math.log1p({zig_bits(b)})))")
    add("expm1", f"{ZM}expm1({rux_bits(b)})", f"@as(i64, @bitCast(std.math.expm1({zig_bits(b)})))")


for b in UNARY_INPUTS:
    add("tanh", f"{ZM}tanh({rux_bits(b)})", f"@as(i64, @bitCast(std.math.tanh({zig_bits(b)})))")
    add("atanh", f"{ZM}atanh({rux_bits(b)})", f"@as(i64, @bitCast(std.math.atanh({zig_bits(b)})))")


for b in UNARY_INPUTS:
    add("sqrt", f"{ZM}sqrt({rux_bits(b)})", f"@as(i64, @bitCast(std.math.sqrt({zig_bits(b)})))")
for b in FINITE:
    for n in EXPS:
        add("scalbn", f"{ZM}scalbn({rux_bits(b)}, {rux_bits(n)})",
            f"@as(i64, @bitCast(std.math.scalbn({zig_bits(b)}, @as(i32, {n}))))")


def zig_program():
    lines = [
        "// Reference of rux/zmath.rux: the Zig 0.14 calls of rux/tests/rux/zmath.rux, one line each.",
        "// Written by rux/tests/rux/zigref/gen_zmath.py; do not edit by hand.",
        "const std = @import(\"std\");",
        "",
        "pub fn main() void {",
        "    @setEvalBranchQuota(100000);",
        "    const out = std.io.getStdOut().writer();",
    ]
    for _, _, zig_expr in CASES:
        lines.append(f"    out.print(\"{{d}}\\n\", .{{{zig_expr}}}) catch {{}};")
    lines += ["}", ""]
    return "\n".join(lines)


def run_zig(src):
    with tempfile.TemporaryDirectory() as d:
        d = Path(d)
        (d / "ref.zig").write_text(src)
        exe = d / "ref"
        subprocess.run([ZIG, "build-exe", str(d / "ref.zig"), "-femit-bin=" + str(exe),
                        "--cache-dir", str(d / "cache")], check=True, capture_output=True)
        return subprocess.run([str(exe)], check=True, capture_output=True, text=True).stdout.splitlines()


SECOND_PART = {"sqrt", "log1p", "expm1", "tanh", "atanh"}


def rux_tests(values, second=False):
    # the file rux/tests/rux/zmath.rux holds the groups outside SECOND_PART; zmath_math.rux holds those, to stay
    # under the line limit of rux/check_lines.sh
    out = [
        "# rux/zmath.rux against Zig 0.14 std.math, on binary64 bit patterns. The expected values are the output of",
        "# zigref/zmath.zig, written by zigref/gen_zmath.py. Each group is one test block.",
        "",
        "use rux.zmath as zm",
        "",
    ]
    groups, order = {}, []
    for (group, rux_call, _), got in zip(CASES, values):
        if (group in SECOND_PART) != second:
            continue
        if group not in groups:
            groups[group] = []
            order.append(group)
        groups[group].append(f"  expect_eq({rux_call}, {rux_bits(int(got))})")
    for g in order:
        out.append(f'test "zmath {g}" {{')
        out += groups[g]
        out.append("}")
        out.append("")
    return "\n".join(out)


def main():
    src = zig_program()
    ZIG_FILE.write_text(src)
    values = run_zig(src)
    if len(values) != len(CASES):
        raise SystemExit(f"zig printed {len(values)} lines for {len(CASES)} cases")
    RUX_TEST.write_text(rux_tests(values))
    (HERE.parent / "zmath_math.rux").write_text(rux_tests(values, second=True).replace(
        "# rux/zmath.rux against", "# rux/zmath.rux (second part) against"))
    print(f"wrote {ZIG_FILE} and {RUX_TEST}: {len(CASES)} cases")


if __name__ == "__main__":
    main()
