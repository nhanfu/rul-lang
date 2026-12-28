#!/usr/bin/env python3
"""Writes the reference program zigref/std_math.zig and the tests ../std_math.rux of stdlib/zig/math.rux.

The cases are one table (below). Each case that has a Zig expression is run by Zig 0.14 (ZIG=path, default
/usr/bin/zig0.14); the printed value is the expected value of the Rux test, so the expectations come from Zig
wherever Zig has the function. Cases whose Zig call is an error (overflow, zero denominator) are dropped from the
tests: the Rux module stops with std::panic() there and is not tested by expect_eq. Cases with no Zig function
(sign, the cases of gcd and lcm with a negative argument, is_power_of_two of a non-positive number) carry their
expected value in the table, with the reason in a comment.

Run: python3 rux/tests/rux/zigref/gen_std_math.py
"""
import os
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
RUX_TEST = HERE.parent / "std_math.rux"
ZIG_FILE = HERE / "std_math.zig"
ZIG = os.environ.get("ZIG", "/usr/bin/zig0.14")

MAX = 9223372036854775807
MIN = -9223372036854775808


def rux_int(v):
    # Rux has no unary minus on literals in this position: write negatives as 0 - n.
    if v < 0:
        return f"(0 - {-v})" if v != MIN else "(0 - 9223372036854775807 - 1)"
    return str(v)


def zig_int(v):
    return f"@as(i64, {v})"


# Each case: (group, rux expression over the module zm, zig expression or None, python expectation or None).
CASES = []


def add(group, rux_call, zig_expr=None, expect=None):
    CASES.append((group, rux_call, zig_expr, expect))


ZM = "zm::"

# clamp: Zig 0.14 std.math.clamp
for v, lo, hi in [(5, 0, 3), (-5, 0, 3), (2, 0, 3), (0, 0, 0), (MIN, MIN, MAX), (MAX, MIN, MAX), (7, -3, -3), (-9, -3, 10)]:
    add("clamp", f"{ZM}clamp({rux_int(v)}, {rux_int(lo)}, {rux_int(hi)})",
        f"std.math.clamp({zig_int(v)}, {zig_int(lo)}, {zig_int(hi)})")

# abs: Zig 0.14 has no std.math.abs for integers; the reference is the builtin @abs (the smallest i64 is
# not tested: the module calls std::panic() there)
for x in [0, 1, -1, 7, -7, MAX, -MAX]:
    add("abs", f"{ZM}abs({rux_int(x)})", f"@abs({zig_int(x)})")

# sign: no Zig 0.14 function; the values of the mathematical sign
for x in [MIN, -5, -1, 0, 1, MAX]:
    add("sign", f"{ZM}sign({rux_int(x)})", None, (x > 0) - (x < 0))

# divTrunc, divFloor, divCeil: Zig 0.14 std.math
DIV = [(7, 2), (-7, 2), (7, -2), (-7, -2), (0, 5), (-6, 3), (MAX, 3), (MIN, 2), (MIN, -2)]
for n, d in DIV:
    add("div_trunc", f"{ZM}div_trunc({rux_int(n)}, {rux_int(d)})", f"std.math.divTrunc(i64, {zig_int(n)}, {zig_int(d)})")
    add("div_floor", f"{ZM}div_floor({rux_int(n)}, {rux_int(d)})", f"std.math.divFloor(i64, {zig_int(n)}, {zig_int(d)})")
    add("div_ceil", f"{ZM}div_ceil({rux_int(n)}, {rux_int(d)})", f"std.math.divCeil(i64, {zig_int(n)}, {zig_int(d)})")

# rem, mod: Zig 0.14 std.math, denominator > 0
for n, d in [(7, 3), (-7, 3), (0, 5), (-6, 3), (MAX, 7), (MIN, 3), (MIN + 1, 1)]:
    add("rem", f"{ZM}rem({rux_int(n)}, {rux_int(d)})", f"std.math.rem(i64, {zig_int(n)}, {zig_int(d)})")
    add("mod", f"{ZM}mod({rux_int(n)}, {rux_int(d)})", f"std.math.mod(i64, {zig_int(n)}, {zig_int(d)})")

# isPowerOfTwo: Zig takes unsigned values; the non-positive ones are 0 by the table
for x in [1, 2, 3, 4, 6, 8, 1 << 62, MAX, 0, -4]:
    if x > 0:
        add("is_power_of_two", f"{ZM}is_power_of_two({rux_int(x)})",
            f"@intFromBool(std.math.isPowerOfTwo(@as(u64, {x})))")
    else:
        add("is_power_of_two", f"{ZM}is_power_of_two({rux_int(x)})", None, 0)

# floorPowerOfTwo, ceilPowerOfTwo, log2Int, log2IntCeil: Zig 0.14 std.math on u64
for x in [1, 2, 3, 5, 8, 9, 1000, MAX, 1 << 62]:
    add("floor_power_of_two", f"{ZM}floor_power_of_two({rux_int(x)})",
        f"std.math.floorPowerOfTwo(u64, {x})")
for x in [1, 2, 3, 5, 8, 9, 1000, 1 << 62, (1 << 61) + 1]:
    add("ceil_power_of_two", f"{ZM}ceil_power_of_two({rux_int(x)})",
        f"std.math.ceilPowerOfTwo(u64, {x}) catch unreachable")
for x in [1, 2, 3, 4, 7, 8, 1000, MAX]:
    add("log2_int", f"{ZM}log2_int({rux_int(x)})", f"std.math.log2_int(u64, {x})")
    add("log2_int_ceil", f"{ZM}log2_int_ceil({rux_int(x)})", f"std.math.log2_int_ceil(u64, {x})")
for b, x in [(10, 1), (10, 9), (10, 10), (10, 999), (10, 1000), (10, 123456789), (3, 26), (3, 27), (7, 48), (7, 49),
               (16, 255), (16, 256), (5, 2), (2, 1024), (1000, 999999999)]:
    add("log_int", f"{ZM}log_int({rux_int(b)}, {rux_int(x)})", f"std.math.log_int(u64, {b}, {x})")

# add, sub, mul and their *_ok forms: Zig 0.14 std.math.add/sub/mul return an error on overflow
PAIRS = [(1, 2), (MAX, 1), (MAX, 0), (MIN, -1), (MIN, 1), (-1, -1), (MAX, MIN), (3, -4), (-3, 4),
         (1 << 40, 1 << 20), (1 << 32, 1 << 31), (-(1 << 32), 1 << 31), (0, MIN), (MIN, 0), (-1, MIN), (MIN, -1),
         (3037000499, 3037000499), (3037000500, 3037000500), (MAX, MAX), (-7, 7)]
for a, b in PAIRS:
    add("add_ok", f"{ZM}add_ok({rux_int(a)}, {rux_int(b)})",
        f"if (std.math.add(i64, {zig_int(a)}, {zig_int(b)})) |_| @as(i64, 1) else |_| @as(i64, 0)")
    add("sub_ok", f"{ZM}sub_ok({rux_int(a)}, {rux_int(b)})",
        f"if (std.math.sub(i64, {zig_int(a)}, {zig_int(b)})) |_| @as(i64, 1) else |_| @as(i64, 0)")
    add("mul_ok", f"{ZM}mul_ok({rux_int(a)}, {rux_int(b)})",
        f"if (std.math.mul(i64, {zig_int(a)}, {zig_int(b)})) |_| @as(i64, 1) else |_| @as(i64, 0)")
    add("add", f"{ZM}add({rux_int(a)}, {rux_int(b)})", f"std.math.add(i64, {zig_int(a)}, {zig_int(b)})")
    add("sub", f"{ZM}sub({rux_int(a)}, {rux_int(b)})", f"std.math.sub(i64, {zig_int(a)}, {zig_int(b)})")
    add("mul", f"{ZM}mul({rux_int(a)}, {rux_int(b)})", f"std.math.mul(i64, {zig_int(a)}, {zig_int(b)})")

# Saturating forms: Zig has none in 0.14; the reference uses the overflow builtins of Zig.
SAT_PREFIX = "fn sat_add(a: i64, b: i64) i64 { const r = @addWithOverflow(a, b); if (r[1] == 0) return r[0]; return if (b > 0) @as(i64, 9223372036854775807) else @as(i64, -9223372036854775808); }\n" \
             "fn sat_sub(a: i64, b: i64) i64 { const r = @subWithOverflow(a, b); if (r[1] == 0) return r[0]; return if (b < 0) @as(i64, 9223372036854775807) else @as(i64, -9223372036854775808); }\n" \
             "fn sat_mul(a: i64, b: i64) i64 { const r = @mulWithOverflow(a, b); if (r[1] == 0) return r[0]; return if ((a < 0) == (b < 0)) @as(i64, 9223372036854775807) else @as(i64, -9223372036854775808); }\n"
for a, b in PAIRS:
    add("add_sat", f"{ZM}add_sat({rux_int(a)}, {rux_int(b)})", f"sat_add({zig_int(a)}, {zig_int(b)})")
    add("sub_sat", f"{ZM}sub_sat({rux_int(a)}, {rux_int(b)})", f"sat_sub({zig_int(a)}, {zig_int(b)})")
    add("mul_sat", f"{ZM}mul_sat({rux_int(a)}, {rux_int(b)})", f"sat_mul({zig_int(a)}, {zig_int(b)})")

# powi: Zig 0.14 std.math.powi (overflow is an error: not tested)
for x, y in [(2, 10), (2, 62), (2, 63), (-2, 3), (-2, 63), (3, 40), (1, 100), (-1, 101), (-1, 100), (0, 5),
             (7, 0), (0, 0), (5, 1), (10, 18), (10, 19), (-3, 39), (-3, 40)]:
    add("powi", f"{ZM}powi({rux_int(x)}, {rux_int(y)})", f"std.math.powi(i64, {zig_int(x)}, {zig_int(y)})")

# gcd, lcm: Zig 0.14 std.math.gcd/lcm are for unsigned integers (taken for the non-negative values);
# the negative arguments take |a|, |b| by the table.
import math as pymath
for a, b in [(12, 18), (0, 5), (5, 0), (17, 31), (1 << 40, 1 << 20), (MAX, 1), (1071, 462), (48, 180)]:
    add("gcd", f"{ZM}gcd({rux_int(a)}, {rux_int(b)})", f"std.math.gcd(@as(u64, {a}), @as(u64, {b}))")
for a, b in [(-12, 18), (12, -18), (-4, -6)]:
    add("gcd", f"{ZM}gcd({rux_int(a)}, {rux_int(b)})", None, pymath.gcd(a, b))
for a, b in [(4, 6), (0, 5), (21, 6), (1 << 31, 3), (7, 13), (1, 1)]:
    # Zig 0.14 has no lcm; the reference is its definition a / gcd(a, b) * b over std.math.gcd
    add("lcm", f"{ZM}lcm({rux_int(a)}, {rux_int(b)})",
        f"(@as(u64, {a}) / std.math.gcd(@as(u64, {a}), @as(u64, {b}))) * @as(u64, {b})")
for a, b in [(-4, 6), (4, -6), (0, -5)]:
    add("lcm", f"{ZM}lcm({rux_int(a)}, {rux_int(b)})", None, abs(a) // pymath.gcd(a, b) * abs(b) if a and b else 0)

# isqrt: Zig 0.14 std.math.sqrt on u64 (non-negative values)
for x in [0, 1, 2, 3, 4, 15, 16, 17, 1000000, MAX, 1 << 62, 3037000499 * 3037000499, 3037000500 * 3037000500 - 1]:
    if x > MAX:
        continue
    add("isqrt", f"{ZM}isqrt({rux_int(x)})", f"std.math.sqrt(@as(u64, {x}))")


def zig_program(cases):
    lines = [
        "// Reference of stdlib/zig/math.rux: the Zig 0.14 calls of rux/tests/rux/std_math.rux, one line each.",
        "// Written by rux/tests/rux/zigref/gen_std_math.py; do not edit by hand.",
        "const std = @import(\"std\");",
        "",
        "fn emit(r: anytype) void {",
        "    const out = std.io.getStdOut().writer();",
        "    const T = @TypeOf(r);",
        "    if (@typeInfo(T) == .error_union) {",
        "        const v = r catch {",
        "            out.print(\"ERR\\n\", .{}) catch {};",
        "            return;",
        "        };",
        "        out.print(\"{d}\\n\", .{v}) catch {};",
        "    } else {",
        "        out.print(\"{d}\\n\", .{r}) catch {};",
        "    }",
        "}",
        "",
        SAT_PREFIX,
        "pub fn main() void {",
    ]
    for group, rux_call, zig_expr, expect in cases:
        if zig_expr is not None:
            lines.append(f"    emit({zig_expr});")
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


def rux_tests(cases, values):
    out = [
        "# stdlib/zig/math.rux (zig.math) against Zig 0.14 std.math: the expected values are the output of",
        "# zigref/std_math.zig, written by zigref/gen_std_math.py. Each group is one test block. The cases on which",
        "# Zig returns an error are not here: the module calls std::panic() there.",
        "",
        "use zig.math as zm",
        "",
    ]
    groups = {}
    order = []
    it = iter(values)
    for group, rux_call, zig_expr, expect in cases:
        if zig_expr is not None:
            got = next(it)
            if got == "ERR":
                continue
            expect_text = got
        elif expect is not None:
            expect_text = str(expect)
        else:
            continue
        if group not in groups:
            groups[group] = []
            order.append(group)
        literal = rux_int(int(expect_text)) if expect_text.lstrip("-").isdigit() else expect_text
        groups[group].append(f"  expect_eq({rux_call}, {literal})")
    for g in order:
        out.append(f'test "zig.math {g}" {{')
        out += groups[g]
        out.append("}")
        out.append("")
    return "\n".join(out)


def main():
    src = zig_program(CASES)
    ZIG_FILE.write_text(src)
    values = run_zig(src)
    expected = sum(1 for c in CASES if c[2] is not None)
    if len(values) != expected:
        sys.exit(f"zig printed {len(values)} lines for {expected} cases")
    RUX_TEST.write_text(rux_tests(CASES, values))
    print(f"wrote {ZIG_FILE} and {RUX_TEST}: {len(CASES)} cases")


if __name__ == "__main__":
    main()
