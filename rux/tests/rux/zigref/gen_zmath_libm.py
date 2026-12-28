#!/usr/bin/env python3
"""Writes zigref/zmath_libm.zig and ../zmath_libm.rux: the tests of rux/zmath_libm.rux against the libm that Zig 0.14
calls for @exp, @log, ... (glibc on Linux). Those functions are not Zig code, so each test checks the distance in
bits between our value and the value Zig gives at run time.

The inputs of the reference go through rt(), which makes them run-time values: Zig evaluates @exp of a
comptime-known value with its own evaluator, which is not the libm used at run time.

Run: python3 rux/tests/rux/zigref/gen_zmath_libm.py   (ZIG=path selects the compiler, default /usr/bin/zig0.14)
"""
import struct
from pathlib import Path
import gen_zmath as g

HERE = Path(__file__).resolve().parent
ZM = "zm::"
EXP_BOUND = 1
RUX_TEST = HERE.parent / "zmath_libm.rux"
ZIG_FILE = HERE / "zmath_libm.zig"


def bits_of(v):
    return struct.unpack("<Q", struct.pack("<d", v))[0]


def signed(b):
    return b - (1 << 64) if b >= (1 << 63) else b


def rux_int(v):
    if v == -(1 << 63):
        return "(0 - 9223372036854775807 - 1)"
    return f"(0 - {-v})" if v < 0 else str(v)


def points(lo, hi, n):
    return [lo + (hi - lo) * i / (n - 1) for i in range(n)]


import random as _random

_rng = _random.Random(1)
EXP_VALUES = [_rng.uniform(-750.0, 712.0) for _ in range(1500)] + points(-745.0, 709.7, 300) + [
    1e-300, -1e-300, 2.0 ** -29, -(2.0 ** -29), 0.34657, -0.34657, 1.0397, -1.0397, 0.5, -0.5, 1.0, -1.0,
    2.0, 1e-10, -1e-10, 0.0, -0.0, 708.3, -708.3, 709.78, -744.4, 0.693147]

CASES = []  # (group, rux call with REF for the reference bits, zig expression)
for v in EXP_VALUES:
    b = bits_of(v)
    CASES.append(("exp", f"{ZM}exp({rux_int(signed(b))}), REF",
                  f"@as(i64, @bitCast(@exp(rt(0x{b:016X}))))"))


LOG_VALUES = [_rng.uniform(0.0, 4.0) for _ in range(300)] + [_rng.uniform(0.0, 1e300) for _ in range(200)] + \
    [_rng.uniform(0.0, 1e-300) for _ in range(100)] + [5e-324, 2.2250738585072014e-308, 1.0, 2.0, 0.5, 10.0,
    1e-5, 1e5, 0.9999999, 1.0000001, -1.0, -0.0, 0.0, float("inf"), 1.7976931348623157e308, 0.1, 0.3, 3.0]
for v in LOG_VALUES:
    b = bits_of(v)
    for name in ("log", "log2", "log10"):
        CASES.append((name, f"{ZM}{name}({rux_int(signed(b))}), REF",
                      f"@as(i64, @bitCast(@{name}(rt(0x{b:016X}))))"))


def zig_program():
    lines = [
        "// Reference of rux/zmath_libm.rux: the libm calls of Zig 0.14 on run-time inputs, one line each.",
        "// Written by rux/tests/rux/zigref/gen_zmath_libm.py; do not edit by hand.",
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
    for _, _, zig_expr in CASES:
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
        "# rux/zmath_libm.rux against the functions that Zig 0.14 calls for @exp, ... (compiler_rt): equal bits.",
        "# Written by zigref/gen_zmath_libm.py; the reference values are the output of zigref/zmath_libm.zig.",
        "",
        "use rux.zmath_libm as zm",
        "",
    ]
    groups = {}
    for (group, call, _), got in zip(CASES, values):
        ref = rux_int(signed(int(got) & ((1 << 64) - 1)))
        groups.setdefault(group, []).append(f"  expect_eq({call.replace('REF', ref)})")
    # one file per group of functions, to stay under the line limit of rux/check_lines.sh
    parts = [
        (RUX_TEST, ["exp"]),
        (HERE.parent / "zmath_libm_log.rux", ["log"]),
        (HERE.parent / "zmath_libm_log2.rux", ["log2", "log10"]),
    ]
    for path, names in parts:
        head = [
            f"# {path.parent.parts[-1]}/{path.name} against the run-time functions of Zig 0.14 (compiler_rt), on binary64",
            "# bit patterns. The expected values are the output of zigref/zmath_libm.zig, written by",
            "# zigref/gen_zmath_libm.py. Each group is one test block.",
            "",
            "use rux.zmath_libm as zm",
            "",
        ]
        body = []
        for name in names:
            body.append(f'test "zmath_libm {name}" {{')
            body += groups.get(name, [])
            body.append("}")
            body.append("")
        path.write_text("\n".join(head + body))
    print(f"wrote {ZIG_FILE} and {RUX_TEST}: {len(CASES)} cases")


if __name__ == "__main__":
    main()
