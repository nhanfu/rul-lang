#!/usr/bin/env python3
# rux/rewrite_arena.py [--check] [--list-arena] FILE...: renames the keyword `region` to `arena` in Rux sources (N7 R4).
#
# It works on the identifier tokens, as the lexer of rux/rx/base.rux reads them: a comment runs from `#` to the end of
# its line, a string from `"` to the next `"` (a backslash skips the character after it). Only an identifier that is
# exactly `region` changes; names that contain it (`r_region`, `region_named`), comments and strings do not.
# --check changes nothing and exits 1 when a file would change. --list-arena prints the lines where `arena` is an
# identifier already (they must be looked at before the rewrite: `arena` is the new keyword).
import sys

LETTERS = set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ_")
DIGITS = set("0123456789")


def scan(text):
    """Yields (kind, start, end, word): kind is 'ident', 'comment', 'string' or 'other'."""
    i = 0
    n = len(text)
    while i < n:
        c = text[i]
        if c == "#":
            j = text.find("\n", i)
            j = n if j < 0 else j
            yield ("comment", i, j, None)
            i = j
        elif c == '"':
            j = i + 1
            while j < n and text[j] != '"' and text[j] != "\n":
                j += 2 if text[j] == "\\" else 1
            j = min(j + 1, n)
            yield ("string", i, j, None)
            i = j
        elif c in LETTERS:
            j = i + 1
            while j < n and (text[j] in LETTERS or text[j] in DIGITS):
                j += 1
            yield ("ident", i, j, text[i:j])
            i = j
        else:
            yield ("other", i, i + 1, None)
            i += 1


def rewrite(text):
    out = []
    last = 0
    count = 0
    for kind, s, e, word in scan(text):
        if kind == "ident" and word == "region":
            out.append(text[last:s])
            out.append("arena")
            last = e
            count += 1
    out.append(text[last:])
    return "".join(out), count


def arena_idents(text):
    found = []
    line = 1
    for kind, s, e, word in scan(text):
        if kind == "ident" and word == "arena":
            found.append(line)
        line += text.count("\n", s, e)
    return found


def main(argv):
    check = "--check" in argv
    listing = "--list-arena" in argv
    files = [a for a in argv if not a.startswith("--")]
    rc = 0
    for f in files:
        with open(f, "rb") as fh:
            raw = fh.read()
        text = raw.decode("utf-8", errors="surrogateescape")
        if listing:
            for ln in arena_idents(text):
                print("%s:%d: arena is an identifier here" % (f, ln))
            continue
        new, count = rewrite(text)
        if count == 0:
            continue
        if check:
            print("needs arena: %s (%d)" % (f, count))
            rc = 1
            continue
        with open(f, "wb") as fh:
            fh.write(new.encode("utf-8", errors="surrogateescape"))
        print("rewrote %s (%d)" % (f, count))
    return rc


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
