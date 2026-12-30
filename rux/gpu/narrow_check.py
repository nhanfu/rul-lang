#!/usr/bin/env python3
"""Check the output of rux/tests/gpu/narrow.rux against a second implementation of the narrow types.

Usage: narrow_check.py SIM.out

The program converts, for every finite code of bf16, f16, fp8 E4M3 and fp8 E5M2: the value of the code,
the middle between it and the next value, and a little above and below that middle; then pseudo-random
numbers (also through the integer clamps) and the special values. Here each conversion picks the nearest
value in the sorted list of all values of the format, ties to the even code, instead of rounding bits.
"""
import bisect
import math
import sys

# name: (exponent bits, fraction bits, bias, code of infinity, code of the largest finite value, NaN code)
FORMATS = [
    ("bf16", 8, 7, 127, 0x7F80, 0x7F7F, 0x7FC0),
    ("f16", 5, 10, 15, 0x7C00, 0x7BFF, 0x7E00),
    ("fp8e4m3", 4, 3, 7, None, 0x7E, 0x7F),
    ("fp8e5m2", 5, 2, 15, 0x7C, 0x7B, 0x7E),
]


class Format:
    def __init__(self, name, ebits, m, bias, inf, top, nan):
        self.name, self.inf, self.top, self.nan = name, inf, top, nan
        self.sign = 1 << (ebits + m)
        self.values = []
        for code in range(top + 1):
            e, f = code >> m, code & ((1 << m) - 1)
            v = math.ldexp(f, 1 - bias - m) if e == 0 else math.ldexp((1 << m) + f, e - bias - m)
            self.values.append(v)
        # the value after the largest one, were the exponent unbounded: what infinity rounds against
        self.values.append(2 * self.values[-1] - self.values[-2])

    def value(self, code):
        return self.values[code]

    def encode(self, x):
        if math.isnan(x):
            return self.nan
        sign = self.sign if math.copysign(1.0, x) < 0 else 0
        a = abs(x)
        v = self.values
        if a >= v[-1]:
            code = self.top + 1
        else:
            hi = bisect.bisect_left(v, a)
            if v[hi] == a:
                code = hi
            else:
                below, above = a - v[hi - 1], v[hi] - a
                code = hi - 1 if below < above or (below == above and (hi - 1) % 2 == 0) else hi
        if code > self.top:
            # E4M3 has no infinity and clamps
            code = self.top if self.inf is None else self.inf
        return sign + code


def clamp(x, lo, hi):
    return 0 if math.isnan(x) else max(lo, min(hi, int(x)))


def expected():
    formats = [Format(*f) for f in FORMATS]
    for fmt in formats:
        for code in range(fmt.top + 1):
            v = fmt.value(code)
            after = fmt.value(code + 1) if code < fmt.top else v + (v - fmt.value(code - 1))
            mid = (v + after) * 0.5
            yield from (fmt.encode(v), fmt.encode(mid), fmt.encode(mid * 1.000000000001),
                        fmt.encode(mid * -0.999999999999))
    for k in range(4000):
        x = float(k * 104729 % 199999 - 99999) * 2.0 ** (k % 50 - 25)
        for fmt in formats:
            yield fmt.encode(x)
        yield from (clamp(x, -128, 127), clamp(x, 0, 255), clamp(x, -8, 7), clamp(x, 0, 15))
    for fmt in formats:
        yield from (fmt.encode(v) for v in (0.0, -0.0, math.inf, -math.inf, math.nan))


def main():
    with open(sys.argv[1]) as f:
        got = [int(w) for w in f.read().split()]
    want = list(expected())
    if len(got) != len(want):
        sys.exit("%d values from the program, %d expected" % (len(got), len(want)))
    for i, (a, b) in enumerate(zip(got, want)):
        if a != b:
            sys.exit("value %d: the program gives %d, expected %d" % (i, a, b))
    print("%d conversions equal to the reference" % len(want))


if __name__ == "__main__":
    main()
