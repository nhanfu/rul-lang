#!/usr/bin/env python3
"""Writes zigref/zmath_trig.zig and ../zmath_trig.rux: the tests of rux/zmath_trig.rux (cbrt, atan, atan2, asin,
acos) against Zig 0.14 std.math, on binary64 bit patterns. Same method as gen_zmath.py, which provides the helpers.

Run: python3 rux/tests/rux/zigref/gen_zmath_trig.py
"""
from pathlib import Path
import gen_zmath as g

HERE = Path(__file__).resolve().parent
ZM = "zm::"
g.CASES.clear()
g.RUX_TEST = HERE.parent / "zmath_trig.rux"
g.ZIG_FILE = HERE / "zmath_trig.zig"

TRIG_EXTRA = [0.1, -0.1, 0.2, 0.5, -0.5, 0.9, -0.9, 0.99, -0.99, 0.999999, 1.0000001, -1.0000001, 1.5, -1.5,
              2.5, -2.5, 100.0, -100.0, 1e-9, -1e-9, 0.3, 0.7, 0.8, 1e-300, 1e300, 3.0, -3.0, 0.6, -0.6,
              0.44, 0.66, 0.9999, 0.25, -0.25, 1.1, -1.1, 2.0, -2.0, 0.85, 0.0625]
INPUTS = sorted(set(g.UNARY_INPUTS + [g.bits_of(v) for v in TRIG_EXTRA]))

for b in INPUTS:
    g.add("cbrt", f"{ZM}cbrt({g.rux_bits(b)})", f"@as(i64, @bitCast(std.math.cbrt({g.zig_bits(b)})))")
    g.add("atan", f"{ZM}atan({g.rux_bits(b)})", f"@as(i64, @bitCast(std.math.atan({g.zig_bits(b)})))")
    g.add("asin", f"{ZM}asin({g.rux_bits(b)})", f"@as(i64, @bitCast(std.math.asin({g.zig_bits(b)})))")
    g.add("acos", f"{ZM}acos({g.rux_bits(b)})", f"@as(i64, @bitCast(std.math.acos({g.zig_bits(b)})))")

PAIR_VALUES = [0.0, -0.0, 1.0, -1.0, 0.5, -0.5, 2.0, -2.0, 3.0, -3.0, 1e-10, -1e-10, 1e10, -1e10, 0.25,
               float("inf"), float("-inf"), 1.5, -1.5, 100.0, -0.001, 0.001]
PAIR_BITS = sorted(set([g.bits_of(v) for v in PAIR_VALUES] + [0x7FF8000000000000, 0x3FF0000000000000]))
for y in PAIR_BITS:
    for x in PAIR_BITS:
        g.add("atan2", f"{ZM}atan2({g.rux_bits(y)}, {g.rux_bits(x)})",
              f"@as(i64, @bitCast(std.math.atan2({g.zig_bits(y)}, {g.zig_bits(x)})))")

if __name__ == "__main__":
    src = g.zig_program()
    g.ZIG_FILE.write_text(src)
    values = g.run_zig(src)
    if len(values) != len(g.CASES):
        raise SystemExit(f"zig printed {len(values)} lines for {len(g.CASES)} cases")
    g.RUX_TEST.write_text(g.rux_tests(values).replace("use rux.zmath as zm", "use rux.zmath_trig as zm").replace("zmath ", "zmath_trig ").replace("rux/zmath.rux", "rux/zmath_trig.rux"))
    print(f"wrote {g.ZIG_FILE} and {g.RUX_TEST}: {len(g.CASES)} cases")
