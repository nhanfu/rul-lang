#!/usr/bin/env python3
"""Differential test of packages/csv: the built driver against Python's csv module (well-formed tables) and against
the rules of the header (random bytes).

usage: check.py DRIVER [SEED]"""
import csv
import io
import random
import struct
import subprocess
import sys


def model(text, delim):
    """the events of the header of csv.rux, written again"""
    out, mode, was_cr, begun = [], "field", False, False
    for c in text:
        if mode == "quoted":
            was_cr = False
            if c == 34:
                mode = "after"
            else:
                out.append(("b", c))
            continue
        cr, was_cr = was_cr, False
        if cr and c == 10:
            continue
        if c == delim:
            out.append(("F",))
            mode, begun = "field", True
        elif c in (10, 13):
            out.append(("R",))
            mode, begun, was_cr = "field", False, c == 13
        elif c == 34:
            begun = True
            if mode == "field":
                mode = "quoted"
            elif mode == "after":
                mode = "quoted"
                out.append(("b", 34))
            else:
                return out + [("E",)]
        elif mode == "after":
            return out + [("E",)]
        else:
            begun, mode = True, "plain"
            out.append(("b", c))
    if mode == "quoted":
        return out + [("E",)]
    if begun:
        out.append(("R",))
    return out


def table_of(events):
    rows, row, cell = [], [], bytearray()
    for e in events:
        if e[0] == "b":
            cell.append(e[1])
        elif e[0] in "FR":
            row.append(bytes(cell))
            cell = bytearray()
            if e[0] == "R":
                rows.append(row)
                row = []
    return rows


def parse_events(out, i):
    events = []
    while True:
        k = chr(out[i])
        i += 1
        if k == ".":
            return events, i
        if k == "b":
            events.append(("b", out[i]))
            i += 1
        else:
            events.append((k,))


def main():
    rng = random.Random(int(sys.argv[2]) if len(sys.argv) > 2 else 1)
    cases = []
    alphabet = 'ab ,;"\r\n\té'.encode("latin-1") + bytes([0, 200])
    for _ in range(1500):
        delim = rng.choice([44, 59, 9])
        rows = [["".join(rng.choice('ab ,;"\r\n\t') for _ in range(rng.choice([0, 1, 2, 3, 8]))) for _ in range(rng.randrange(1, 5))]
                for _ in range(rng.randrange(1, 5))]
        s = io.StringIO()
        csv.writer(s, delimiter=chr(delim), lineterminator=rng.choice(["\r\n", "\n"])).writerows(rows)
        cases.append((s.getvalue().encode(), delim, [[c.encode() for c in r] for r in rows]))
    for _ in range(3000):
        delim = rng.choice([44, 59])
        cases.append((bytes(rng.choice(alphabet) for _ in range(rng.randrange(0, 40))), delim, None))
    cases.append((b'x,"' + b"y" * 70000 + b'"\n', 44, None))
    stdin = b"".join(struct.pack("<IB", len(t), d) + t for t, d, _ in cases)
    run = subprocess.run([sys.argv[1]], input=stdin, capture_output=True, timeout=120)
    if run.returncode != 0:
        print(f"FAIL the driver exits with {run.returncode}")
        return 1
    out, i, bad = run.stdout, 0, 0
    for n, (text, delim, rows) in enumerate(cases):
        events, i = parse_events(out, i)
        j = out.index(255, i) if rows is not None or len(text) < 60000 else len(out) - 1
        again, i = out[i:j], j + 1
        want = model(text, delim)
        ok = events == want
        if ok and rows is not None:
            ok = table_of(events) == rows
        if ok and want[-1:] != [("E",)] and len(text) < 60000:
            # the writer helpers give a text that reads as the same table
            ok = table_of(model(again, delim)) == table_of(want)
        if not ok:
            bad += 1
            if bad <= 5:
                print(f"FAIL case {n}: {text[:60]!r} delim {delim}: {events[:20]}")
    print(f"csv: {len(cases) - bad} of {len(cases)} cases right")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
