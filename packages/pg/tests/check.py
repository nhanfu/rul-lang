#!/usr/bin/env python3
"""Test of packages/pg: the built driver reads server messages that are encoded here, and the client messages it
builds are compared with the protocol's bytes.

usage: check.py DRIVER [SEED]"""
import random
import struct
import subprocess
import sys


def msg(kind, body):
    return kind + struct.pack(">I", len(body) + 4) + body


def word(rng, lo=0):
    return bytes(rng.choice(b"abcXYZ019_") for _ in range(rng.randrange(lo, 12)))


def one(rng):
    """(bytes, the line the driver prints)"""
    k = rng.choice("RZTTDDDEES")
    if k == "R":
        code = rng.choice([0, 3, 5, 10])
        body = struct.pack(">i", code) + (b"abcd" if code else b"")
        fields = [code]
    elif k == "Z":
        body = rng.choice([b"I", b"T", b"E"])
        fields = [body[0]]
    elif k == "T":
        n = rng.choice([0, 1, 2, 5, 40])
        body, fields = struct.pack(">h", n), [n]
        for _ in range(n):
            name, oid = word(rng), rng.choice([16, 20, 23, 25, 1700, 4294967295])
            size, fmt = rng.choice([-1, 1, 4, 8]), rng.choice([0, 1])
            body += name + b"\0" + struct.pack(">IhIhih", 0, 0, oid, size, -1, fmt)
            fields += [name, oid, size, fmt]
    elif k == "D":
        n = rng.choice([0, 1, 2, 5, 40])
        body, fields = struct.pack(">h", n), [n]
        for _ in range(n):
            if rng.random() < 0.2:
                body += struct.pack(">i", -1)
                fields += [-1, b""]
            else:
                v = word(rng)
                body += struct.pack(">i", len(v)) + v
                fields += [len(v), v]
    elif k == "E":
        parts = [(b"S", b"ERROR"), (b"C", b"42" + word(rng)), (b"M", word(rng, 1))]
        rng.shuffle(parts)
        parts = parts[: rng.randrange(0, 4)]
        body, where = b"", {}
        for t, v in parts:
            where[t] = (len(body) + 1, v)
            body += t + v + b"\0"
        body += b"\0"
        fields = [where.get(b"M", (-1,))[0], where.get(b"C", (-1,))[0]]
        fields += [where[t][1] for t in (b"M", b"C") if t in where]
    else:
        body = word(rng) + b"\0" + word(rng) + b"\0"
        fields = []
    line = b"".join((str(f).encode() if isinstance(f, int) else f) + b" " for f in [ord(k), len(body)] + fields)
    return msg(k.encode(), body), line


def run(driver, stdin):
    r = subprocess.run([driver], input=stdin, capture_output=True, timeout=120)
    if r.returncode != 0:
        print(f"FAIL the driver exits with {r.returncode}")
        sys.exit(1)
    lines, _, out = r.stdout.partition(b"OUT\n")
    return lines.split(b"\n")[:-1], out


def main():
    driver = sys.argv[1]
    rng = random.Random(int(sys.argv[2]) if len(sys.argv) > 2 else 1)
    total = bad = 0
    msgs = [one(rng) for _ in range(4000)]
    msgs.append((msg(b"D", struct.pack(">hi", 1, 1000000) + b"z" * 1000000), b"68 1000006 1 1000000 " + b"z" * 100 + b" "))
    got, out = run(driver, b"".join(m for m, _ in msgs))
    total += len(msgs)
    for i, (_, want) in enumerate(msgs):
        if i >= len(got) or got[i] != want:
            bad += 1
            if bad <= 5:
                print(f"FAIL message {i}: want {want[:80]!r}, got {got[i][:80] if i < len(got) else None!r}")
    startup = struct.pack(">I", 196608) + b"user\0postgres\0\0"
    want = struct.pack(">I", len(startup) + 4) + startup + msg(b"Q", b"select 1\0") + msg(b"X", b"")
    total += 1
    if out != want:
        bad += 1
        print(f"FAIL the client messages: {out!r}")
    broken = [
        b"\0\0\0\0\4",
        b"Z\0\0\0\3",
        b"D\x7f\xff\xff\xff",
        msg(b"D", struct.pack(">hi", 1, 5) + b"ab"),
        msg(b"D", struct.pack(">hi", 2, 1) + b"a"),
        msg(b"D", struct.pack(">hi", 1, -2)),
        msg(b"T", struct.pack(">h", 1) + b"name"),
        msg(b"T", struct.pack(">h", 1) + b"n\0" + b"\0" * 17),
        msg(b"T", struct.pack(">h", 2000)),
        msg(b"R", b"\0\0"),
        msg(b"Z", b""),
    ]
    for b in broken:
        total += 1
        got, _ = run(driver, b + msg(b"Z", b"I"))
        if got != [b"!"]:
            bad += 1
            print(f"FAIL {b!r} is not refused: {got[:3]}")
    print(f"pg: {total - bad} of {total} cases right")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
