#!/usr/bin/env python3
"""Differential test of packages/ui: random trees, laid out and drawn by the built driver and by a second, recursive
reading of the rules in the header of ui.rux.

usage: check.py DRIVER [SEED]"""
import random
import subprocess
import sys

HUG, FIXED, FILL = 0, 1, 2
TITLE, MUTED, ACCENT, REVERSE = 1, 2, 3, 16


class Node:
    def __init__(self, kind, style=0, action=0):
        self.kind, self.style, self.action = kind, style, action
        self.label, self.kids, self.gap = b"", [], 0
        self.wmode = self.hmode = HUG
        self.wval = self.hval = 0
        if kind in ("rule", "meter"):
            self.wmode = FILL
        if kind == "spacer":
            self.wmode = self.hmode = FILL


def clamp(v, lo, hi):
    return max(lo, min(v, hi))


def cells(label):
    return sum(1 for b in label if b & 0xC0 != 0x80)


def natural(n):
    for k in n.kids:
        natural(k)
    w = h = 0
    c = cells(n.label)
    if n.kind == "text":
        w, h = c, 1
    elif n.kind in ("button", "check"):
        w, h = c + 4, 1
    elif n.kind == "rule":
        h = 1
    elif n.kind == "meter":
        w, h = 10, 1
    elif n.kind in ("col", "row", "panel"):
        gaps = n.gap * max(len(n.kids) - 1, 0)
        if n.kind == "row":
            w = sum(k.nw for k in n.kids) + gaps
            h = max([k.nh for k in n.kids], default=0)
        else:
            w = max([k.nw for k in n.kids], default=0)
            h = sum(k.nh for k in n.kids) + gaps
        if n.kind == "panel":
            w, h = max(w, c + 2) + 2, h + 2
    if n.wmode == FIXED:
        w = n.wval
    if n.hmode == FIXED:
        h = n.hval
    n.nw, n.nh = clamp(w, 0, 100000), clamp(h, 0, 100000)


def place(n):
    ix, iy, iw, ih = n.x, n.y, n.w, n.h
    if n.kind == "panel":
        ix, iy, iw, ih = ix + 1, iy + 1, clamp(iw - 2, 0, 200), clamp(ih - 2, 0, 200)
    row = n.kind == "row"
    inner = n.w if row else n.h
    if n.kind == "panel":
        inner -= 2
    total = sum(k.nw if row else k.nh for k in n.kids) + n.gap * max(len(n.kids) - 1, 0)
    free = clamp(inner - total, 0, 200)
    filling = [k for k in n.kids if (k.wmode if row else k.hmode) == FILL]
    used = 0
    for k in n.kids:
        extra = 0
        if k in filling:
            i = filling.index(k)
            extra = free // len(filling) + (1 if i < free % len(filling) else 0)
        if row:
            w = clamp(k.nw + extra, 0, clamp(iw - used, 0, 200))
            h = clamp(ih if k.hmode == FILL else k.nh, 0, ih)
            k.x, k.y = ix + clamp(used, 0, iw), iy
            used += w + n.gap
        else:
            h = clamp(k.nh + extra, 0, clamp(ih - used, 0, 200))
            w = clamp(iw if k.wmode == FILL else k.nw, 0, iw)
            k.x, k.y = ix, iy + clamp(used, 0, ih)
            used += h + n.gap
        k.w, k.h = w, h
        place(k)


def preorder(n):
    yield n
    for k in n.kids:
        yield from preorder(k)


def draw(root, cols, rows, focus):
    grid = [[(" ", 0)] * cols for _ in range(rows)]

    def put(x, y, ch, style):
        if 0 <= x < cols and 0 <= y < rows:
            grid[y][x] = (ch, style)

    def text(n, x, y, room, style):
        for i, ch in enumerate(n.label.decode()):
            if i < room:
                put(x + i, y, "?" if ord(ch) < 32 or ord(ch) == 127 else ch, style)

    targets = [n.action for n in preorder(root) if n.kind in ("button", "check") and n.action > 0]
    if focus not in targets:
        focus = targets[0] if targets else 0
    for n in preorder(root):
        x, y, w, h = n.x, n.y, n.w, n.h
        if w <= 0 or h <= 0:
            continue
        if n.kind == "panel" and w >= 2 and h >= 2:
            for i in range(1, w - 1):
                put(x + i, y, "─", MUTED)
                put(x + i, y + h - 1, "─", MUTED)
            for i in range(1, h - 1):
                put(x, y + i, "│", MUTED)
                put(x + w - 1, y + i, "│", MUTED)
            for cx, cy, ch in ((x, y, "┌"), (x + w - 1, y, "┐"), (x, y + h - 1, "└"), (x + w - 1, y + h - 1, "┘")):
                put(cx, cy, ch, MUTED)
            text(n, x + 2, y, clamp(w - 4, 0, 200), TITLE)
        elif n.kind == "text":
            text(n, x, y, w, n.style)
        elif n.kind in ("button", "check"):
            style = REVERSE if n.action == focus and focus else 0
            for i in range(w):
                put(x + i, y, " ", style)
            if w >= 4:
                put(x, y, "[", style)
                if n.kind == "check":
                    put(x + 1, y, "x" if n.style else " ", style)
                    put(x + 2, y, "]", style)
                    text(n, x + 4, y, w - 4, style)
                else:
                    put(x + w - 1, y, "]", style)
                    text(n, x + 2, y, w - 4, style)
        elif n.kind == "rule":
            for i in range(w):
                put(x + i, y, "─", MUTED)
        elif n.kind == "meter":
            full = w * clamp(n.value, 0, n.max) // n.max
            for i in range(w):
                put(x + i, y, "█" if i < full else "░", ACCENT if i < full else MUTED)
    return ["".join(c for c, _ in r) for r in grid] + ["".join(chr(65 + s) for _, s in r) for r in grid]


WORDS = ["a", "bb", "Hello", "Việc", "x y", "Nhân", "0123456789", "é", "\x01z", ""]


def gen(rng, depth, ops):
    """one child of an open container: its node, and its operations appended to ops"""
    kind = rng.choice(["text", "text", "button", "check", "rule", "spacer", "meter"] + (["col", "row", "panel"] * 2 if depth < 3 else []))
    style = rng.randrange(6)
    n = Node(kind, style)
    if kind == "text":
        ops += [ord("T"), style]
    elif kind == "button":
        n.action = rng.randrange(0, 5)
        ops += [ord("B"), n.action]
    elif kind == "check":
        n.action, n.style = rng.randrange(0, 5), rng.randrange(2)
        ops += [ord("K"), n.action, n.style]
    elif kind == "rule":
        ops += [ord("N")]
    elif kind == "spacer":
        ops += [ord("S")]
    elif kind == "meter":
        value, top = rng.randrange(0, 30), rng.randrange(0, 20)
        n.value, n.max = value, max(top, 1)
        ops += [ord("M"), value, top]
    else:
        ops += [ord({"col": "C", "row": "R", "panel": "P"}[kind])]
    if kind in ("text", "button", "check", "panel") and rng.random() < 0.9:
        n.label = rng.choice(WORDS).encode()
        ops += [ord("L"), len(n.label), *n.label]
    if rng.random() < 0.25:
        n.wmode, v = rng.randrange(3), rng.randrange(0, 30)
        ops += [ord("w"), n.wmode, v]
        n.wval = v
    if rng.random() < 0.2:
        n.hmode, v = rng.randrange(3), rng.randrange(0, 8)
        ops += [ord("h"), n.hmode, v]
        n.hval = v
    if kind in ("col", "row", "panel"):
        if rng.random() < 0.3:
            n.gap = rng.randrange(0, 4)
            ops += [ord("g"), n.gap]
        for _ in range(rng.randrange(0, 5)):
            n.kids.append(gen(rng, depth + 1, ops))
        ops += [ord("X")]
    return n


def case(rng):
    cols, rows = rng.choice([(1, 1), (8, 4), (20, 8), (40, 12), (80, 24), (200, 60)])
    kind = rng.choice(["col", "row", "panel"])
    root = Node(kind)
    ops = [cols, rows, ord({"col": "C", "row": "R", "panel": "P"}[kind])]
    if rng.random() < 0.5:
        root.wmode = root.hmode = FILL
        ops += [ord("w"), FILL, 0, ord("h"), FILL, 0]
    for _ in range(rng.randrange(0, 6)):
        root.kids.append(gen(rng, 1, ops))
    focus = rng.randrange(0, 5)
    ops += [ord("F"), focus, ord("X"), ord("E")]
    natural(root)
    root.x = root.y = 0
    root.w = cols if root.wmode == FILL else clamp(root.nw, 0, cols)
    root.h = rows if root.hmode == FILL else clamp(root.nh, 0, rows)
    place(root)
    return bytes(ops), draw(root, cols, rows, focus), sum(1 for _ in preorder(root))


def main():
    rng = random.Random(int(sys.argv[2]) if len(sys.argv) > 2 else 1)
    cases = []
    while len(cases) < 600:
        stdin, want, size = case(rng)
        if size <= 200:
            cases.append((stdin, want))
    run = subprocess.run([sys.argv[1]], input=b"".join(c for c, _ in cases), capture_output=True, timeout=200)
    if run.returncode != 0:
        print(f"FAIL the driver exits with {run.returncode}")
        return 1
    out = run.stdout.decode("utf-8", "replace").split("\n")[:-1]
    at = bad = 0
    for i, (stdin, want) in enumerate(cases):
        got = out[at:at + len(want)]
        at += len(want)
        if got != want:
            bad += 1
            if bad <= 3:
                print(f"FAIL case {i}: {list(stdin)}")
                for w, g in zip(want, got):
                    if w != g:
                        print(f"  want {w!r}\n  got  {g!r}")
                        break
    print(f"ui: {len(cases) - bad} of {len(cases)} trees right")
    return 1 if bad or at != len(out) else 0


if __name__ == "__main__":
    sys.exit(main())
