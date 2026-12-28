#!/usr/bin/env python3
"""Runs the built checklist on a few key sequences and compares the screen that the terminal would show.

usage: screen.py COMMAND [ARG ...]"""
import re
import subprocess
import sys

TOP = [
    "┌─ Việc cần làm ───────────────────────┐",
    "│{0} Read the plan                     │",
    "│{1} Write the package                 │",
    "│{2} Prove every index                 │",
    "│{3} Run the gates                     │",
    "│{4} Report to Nhân                    │",
    "│──────────────────────────────────────│",
    "│Done {n} of 5 {bar}                │",
    "│                                      │",
    "│                                      │",
    "│[ Clear all ]                 [ Quit ]│",
    "└──────────────────────────────────────┘",
]


def expected(done):
    marks = ["[x]" if i in done else "[ ]" for i in range(5)]
    bar = "█" * (2 * len(done)) + "░" * (10 - 2 * len(done))
    return [line.format(*marks, n=len(done), bar=bar) for line in TOP]


def screen(data, cols=40, rows=12):
    grid = [[" "] * cols for _ in range(rows)]
    x = y = i = 0
    text = data.decode()
    while i < len(text):
        if text[i] == "\x1b":
            m = re.compile(r"\x1b\[([0-9;]*)([HJm])").match(text, i)
            if m.group(2) == "H":
                row, col = m.group(1).split(";")
                y, x = int(row) - 1, int(col) - 1
            if m.group(2) == "J":
                grid = [[" "] * cols for _ in range(rows)]
            i = m.end()
            continue
        grid[y][x] = text[i]
        x, i = x + 1, i + 1
    return ["".join(r) for r in grid]


CASES = [
    (b"", []),
    (b" ", [0]),
    (b"jj jj \n", [2]),
    (b"  ", []),
    (b"k k ", []),
    (b"\x1b[B \x1b[B ", [1, 2]),
    (b" j j jj ", [0, 1, 2, 4]),
    (b" q ", [0]),
]


def main():
    bad = 0
    for keys, done in CASES:
        run = subprocess.run(sys.argv[1:], input=keys, capture_output=True, timeout=20)
        got = screen(run.stdout)
        if run.returncode != 0 or got != expected(done):
            bad += 1
            print(f"FAIL keys {keys!r} (exit {run.returncode}):")
            print("\n".join(got))
    print(f"checklist: {len(CASES) - bad} of {len(CASES)} screens right")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
