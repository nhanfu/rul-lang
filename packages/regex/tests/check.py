#!/usr/bin/env python3
"""Differential test of packages/regex: the built driver against Python's re on random patterns of the subset.

usage: check.py DRIVER [SEED]"""
import random
import re
import struct
import subprocess
import sys

TEXT = b"abc01_ -.\n\t]^$x" + bytes([0, 200, 255])


def byte_of_class(rng):
    return rng.choice([b"a", b"b", b"c", b"0", b"1", b"_", b" ", b"\\-", b"\\.", b"\\]", b"\\^", b"\\n", b"\\d", b"\\w", b"\\s", b"\\D", b"\\W", b"\\S", b"\\\\"])


def gen(rng, depth):
    """(ours, python) of one random pattern"""
    def atom():
        k = rng.randrange(10 if depth < 3 else 8)
        if k < 3:
            c = rng.choice([b"a", b"b", b"c", b"0", b"_", b" ", b"-", b"x", bytes([200])])
            return c, c
        if k == 3:
            return b".", b"."
        if k == 4:
            e = rng.choice([b"\\d", b"\\w", b"\\s", b"\\D", b"\\W", b"\\S", b"\\n", b"\\t", b"\\.", b"\\*", b"\\(", b"\\[", b"\\|", b"\\$"])
            return e, e
        if k in (5, 6):
            items = b""
            for _ in range(rng.randrange(1, 4)):
                if rng.random() < 0.3:
                    lo, hi = sorted(rng.sample(b"abc019AZaz", 2))
                    items += bytes([lo]) + b"-" + bytes([hi])
                else:
                    items += byte_of_class(rng)
            c = b"[" + (b"^" if rng.random() < 0.3 else b"") + items + b"]"
            return c, c
        if k == 7:
            c = rng.choice([b"^", b"$"])
            return c, (b"^" if c == b"^" else b"\\Z")
        a, b = gen(rng, depth + 1)
        return b"(" + a + b")", b"(?:" + b + b")"

    ours, py = b"", b""
    for branch in range(rng.choice([1, 1, 1, 2, 3])):
        if branch:
            ours, py = ours + b"|", py + b"|"
        for _ in range(rng.randrange(0, 4)):
            a, b = atom()
            if a not in (b"^", b"$") and rng.random() < 0.35:
                q = rng.choice([b"*", b"+", b"?"])
                a, b = a + q, b"(?:" + b + b")" + q
            ours, py = ours + a, py + b
    return ours, py


def main():
    rng = random.Random(int(sys.argv[2]) if len(sys.argv) > 2 else 1)
    cases = []
    while len(cases) < 6000:
        ours, py = gen(rng, 0)
        if len(ours) > 255:
            continue
        text = bytes(rng.choice(TEXT if rng.random() < 0.3 else b"abc01 _\n") for _ in range(rng.choice([0, 1, 2, 4, 8, 16, 40])))
        rx = re.compile(py)
        found = rx.search(text) is not None
        end = -1
        if found:
            end = next(e for e in range(len(text) + 1) if any(
                re.compile(py.replace(b"\\Z", b"\\Z" if e == len(text) else b"(?!)")).fullmatch(text[:e], s) for s in range(e + 1)))
        cases.append((ours, text, f"0 {int(found)} {end} {int(rx.fullmatch(text) is not None)}"))
    for bad, code in [(b"(", 2), (b")", 2), (b"a**b", 0), (b"*a", 2), (b"a|*", 2), (b"[", 2), (b"[]", 2), (b"[b-a]", 2), (b"\\", 2),
                      (b"\\q", 2), (b"^*", 2), (b"(" * 32 + b")" * 32, 3), (b"(" * 31 + b")" * 31, 0)]:
        cases.append((bad, b"", str(code) if code else None))
    # the classic pattern that a backtracking matcher takes exponential time on
    cases.append((b"(a|a)*(a|a)*(a*)*b", b"a" * 30000, "0 0 -1 0"))
    stdin = b"".join(bytes([len(p)]) + p + struct.pack("<H", len(t)) + t for p, t, _ in cases)
    run = subprocess.run([sys.argv[1]], input=stdin, capture_output=True, timeout=120)
    if run.returncode != 0:
        print(f"FAIL the driver exits with {run.returncode}")
        return 1
    out = run.stdout.decode().split("\n")[:-1]
    bad = [(p, t, w, g) for (p, t, w), g in zip(cases, out) if (w is not None and w != g) or (w is None and g[:1] != "0")]
    for p, t, w, g in bad[:10]:
        print(f"FAIL /{p!r}/ on {t[:40]!r}: want {w}, got {g}")
    print(f"regex: {len(cases) - len(bad)} of {len(cases)} cases right, {len(out)} read")
    return 1 if bad or len(out) != len(cases) else 0


if __name__ == "__main__":
    sys.exit(main())
