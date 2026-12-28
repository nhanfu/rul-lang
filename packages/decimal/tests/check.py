#!/usr/bin/env python3
"""Differential test of packages/decimal: the built driver against Python's integers.

usage: check.py DRIVER [SEED]"""
import random
import subprocess
import sys

NONE = -(1 << 63)
MAX = (1 << 63) - 1
DOWN, HALF_UP, HALF_EVEN, FLOOR, CEIL = range(5)


def fits(v):
    return v if -MAX <= v <= MAX else NONE


def round_div(n, d, mode):
    negative = (n < 0) != (d < 0)
    q, r = divmod(abs(n), abs(d))
    if r:
        up = (mode == HALF_UP and 2 * r >= abs(d)
              or mode == HALF_EVEN and (2 * r > abs(d) or 2 * r == abs(d) and q & 1)
              or mode == FLOOR and negative
              or mode == CEIL and not negative)
        q += 1 if up else 0
    return -q if negative else q


def muldiv(a, b, c, mode):
    if NONE in (a, b, c) or c == 0 or not 0 <= mode <= 4:
        return NONE
    # an unrounded quotient of 2^63 or more is refused even when rounding would bring it back
    if abs(a * b) // abs(c) > MAX:
        return NONE
    return fits(round_div(a * b, c, mode))


def rescale(v, frm, to, mode):
    if not (0 <= frm <= 18 and 0 <= to <= 18):
        return NONE
    if to >= frm:
        return muldiv(v, 10 ** (to - frm), 1, mode)
    return muldiv(v, 1, 10 ** (frm - to), mode)


def parse(scale, mode, text):
    if not 0 <= scale <= 18:
        return NONE
    body = text[1:] if text[:1] in ("+", "-") else text
    negative = text[:1] == "-"
    whole, dot, frac = body.partition(".")
    if not (whole + frac) or not all(c in "0123456789" for c in whole + frac):
        return NONE
    n = int(whole + frac)
    have = len(frac)
    if have <= scale:
        v = n * 10 ** (scale - have)
    else:
        v = n // 10 ** (have - scale)
    if v > MAX:
        return NONE
    signed = round_div(-n if negative else n, 10 ** (have - scale), mode) if have > scale else (-v if negative else v)
    return fits(signed)


def fmt(v, scale):
    if v == NONE or not 0 <= scale <= 18:
        return ""
    s = str(abs(v)).rjust(scale + 1, "0")
    if scale:
        s = s[:-scale] + "." + s[-scale:]
    return ("-" if v < 0 else "") + s


def number(rng):
    kind = rng.randrange(8)
    if kind == 0:
        return rng.choice([0, 1, -1, 5, -5, MAX, -MAX, NONE, MAX - 1, 10 ** 18, 10, 100])
    if kind < 4:
        return rng.randrange(-1000, 1001)
    bits = rng.randrange(1, 64)
    return rng.choice([1, -1]) * rng.getrandbits(bits)


def main():
    driver = sys.argv[1]
    rng = random.Random(int(sys.argv[2]) if len(sys.argv) > 2 else 1)
    lines, want = [], []

    def ask(line, answer):
        lines.append(line)
        want.append(answer)

    def value(v):
        return "N" if v == NONE else str(v)

    for _ in range(12000):
        a, b, c, m = number(rng), number(rng), number(rng), rng.randrange(5)
        ask(f"m {a} {b} {c} {m}", value(muldiv(a, b, c, m)))
    for c in range(1, 41):
        for a in range(-60, 61):
            m = rng.randrange(5)
            ask(f"m {a} 1 {c} {m}", value(muldiv(a, 1, c, m)))
    for _ in range(3000):
        a, b = number(rng), number(rng)
        ask(f"a {a} {b}", value(NONE if NONE in (a, b) else fits(a + b)))
        ask(f"s {a} {b}", value(NONE if NONE in (a, b) else fits(a - b)))
    for _ in range(3000):
        v, f, t, m = number(rng), rng.randrange(-1, 20), rng.randrange(-1, 20), rng.randrange(5)
        ask(f"r {v} {f} {t} {m}", value(rescale(v, f, t, m)))
    for _ in range(6000):
        scale, mode = rng.randrange(0, 19), rng.randrange(5)
        whole = "".join(rng.choice("0123456789") for _ in range(rng.randrange(0, 12)))
        frac = "".join(rng.choice("05505123456789") for _ in range(rng.randrange(0, 22)))
        text = rng.choice(["", "", "-", "+"]) + whole + (("." + frac) if rng.random() < 0.7 else "")
        if rng.random() < 0.08:
            i = rng.randrange(len(text) + 1)
            text = text[:i] + rng.choice("x.-+ e") + text[i:]
        text = text.replace(" ", "_")
        ask(f"p {scale} {mode} {text}", value(parse(scale, mode, text)))
    for _ in range(3000):
        v, scale = number(rng), rng.randrange(0, 19)
        ask(f"f {v} {scale}", fmt(v, scale))
    got = subprocess.run([driver], input=("\n".join(lines) + "\n").encode(), capture_output=True, timeout=120)
    if got.returncode != 0:
        print(f"FAIL the driver exits with {got.returncode}")
        return 1
    out = got.stdout.decode().split("\n")[:-1]
    bad = [(q, w, g) for q, w, g in zip(lines, want, out) if w != g]
    for q, w, g in bad[:10]:
        print(f"FAIL {q!r}: want {w}, got {g}")
    print(f"decimal: {len(lines) - len(bad)} of {len(want)} answers right, {len(out)} read")
    return 1 if bad or len(out) != len(want) else 0


if __name__ == "__main__":
    sys.exit(main())
