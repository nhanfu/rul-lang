"""tools/split_parts.py FILE [--limit N] [--dir NAME] [--dry]: split a long .rux program into part files.

doc/design/module-state.md: a part is more text of the same program, read at the place of its `part` line. This tool
moves runs of top-level items that a part may hold (fn, const, record, struct, enum, trait, impl, with the comments
above them) into the folder DIR beside FILE (default: the name of FILE without .rux) and writes `part DIR.NAME` in
their place, so that the program text, read with its parts, is unchanged. Items that a part may not hold (cap, use,
data, region, entry, export, extern, chan, arena, fntable, lemma, default, module, import, declare) stay in FILE.
A run is cut at item boundaries into parts of at most N lines (default 1900). Small runs stay in FILE as long as FILE
is within N lines.
"""
import argparse
import re
import sys
from pathlib import Path

MOVABLE = re.compile(r"^(?:(?:pure|spec|worker|kernel|pipeline|coro)\s+)*(fn|const|record|struct|enum|trait|impl)\b")
OTHER = re.compile(r"^[A-Za-z_]")


def depth_change(line, state):
    """Brace depth change of one line; state is [in_string] carried over lines (a string may span lines)."""
    d, i, n = 0, 0, len(line)
    while i < n:
        c = line[i]
        if state[0]:
            if c == "\\":
                i += 2
                continue
            if c == '"':
                state[0] = False
        elif c == '"':
            state[0] = True
        elif c == "#":
            break
        elif c in "{([":
            d += 1
        elif c in "})]":
            d -= 1
        i += 1
    return d


def items(lines):
    """[(start, end, movable, name)]: top-level items in order, each with the comment and blank lines above it."""
    starts, depth, state = [], 0, [False]
    for i, line in enumerate(lines):
        if depth == 0 and not state[0] and OTHER.match(line):
            starts.append(i)
        depth += depth_change(line, state)
        if depth < 0:
            raise SystemExit(f"line {i + 1}: more closing than opening brackets")
    if depth != 0 or state[0]:
        raise SystemExit("the brackets or the strings of the file do not balance")
    tops = []
    for k, s in enumerate(starts):
        top = s
        floor = starts[k - 1] + 1 if k else 0
        while top > floor and (lines[top - 1].startswith("#") or not lines[top - 1].strip()):
            top -= 1
        tops.append(top if k else 0)
    out = []
    for k, s in enumerate(starts):
        end = tops[k + 1] if k + 1 < len(starts) else len(lines)
        name = re.search(r"(?:fn|const|record|struct|enum|trait|impl)\s+(?:[A-Za-z_]\w*::)?([A-Za-z_]\w*)", lines[s])
        out.append((tops[k], end, bool(MOVABLE.match(lines[s])), name.group(1) if name else "item"))
    return out


def plan(lines, limit):
    """Runs of movable items, cut into parts of at most `limit` lines, as [(start, end, name)]."""
    runs, cur = [], []
    for it in items(lines):
        if it[2]:
            cur.append(it)
        else:
            if cur:
                runs.append(cur)
            cur = []
    if cur:
        runs.append(cur)
    parts = []
    for run in runs:
        group = []
        for it in run:
            size = it[1] - it[0]
            if size > limit:
                raise SystemExit(f"the item {it[3]} at line {it[0] + 1} has {size} lines, more than {limit}")
            if group and it[1] - group[0][0] > limit:
                parts.append(group)
                group = []
            group.append(it)
        if group:
            parts.append(group)
    # keep the smallest parts in the main file while it stays within the limit
    parts = [(g[0][0], g[-1][1], g[0][3]) for g in parts]
    moved = sum(e - s for s, e, _ in parts)
    main = len(lines) - moved + len(parts)
    for p in sorted(parts, key=lambda p: p[1] - p[0]):
        if main + (p[1] - p[0]) - 1 <= limit:
            parts.remove(p)
            main += p[1] - p[0] - 1
    return sorted(parts), main


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("file")
    ap.add_argument("--limit", type=int, default=1900)
    ap.add_argument("--dir")
    ap.add_argument("--dry", action="store_true")
    a = ap.parse_args()
    path = Path(a.file)
    text = path.read_text()
    lines = text.split("\n")
    if lines and lines[-1] == "":
        lines.pop()
    parts, main_size = plan(lines, a.limit)
    folder = a.dir or path.stem
    names, used = [], set()
    for k, (s, e, name) in enumerate(parts, 1):
        base = f"p{k:02d}_{name.lower()}"[:40]
        while base in used:
            base += "_"
        used.add(base)
        names.append(base)
    for (s, e, _), n in zip(parts, names):
        print(f"{folder}/{n}.rux: lines {s + 1} to {e}, {e - s} lines")
    print(f"{path}: {main_size} lines after the split, {len(parts)} parts")
    if main_size > a.limit:
        sys.exit(f"{path} would still have {main_size} lines")
    if a.dry:
        return
    out, at = [], 0
    target = path.parent / folder
    target.mkdir(exist_ok=True)
    for (s, e, _), n in zip(parts, names):
        out += lines[at:s]
        out.append(f"part {folder}.{n}")
        body = lines[s:e]
        (target / f"{n}.rux").write_text("\n".join(body) + "\n")
        at = e
    out += lines[at:]
    path.write_text("\n".join(out) + "\n")


if __name__ == "__main__":
    main()
