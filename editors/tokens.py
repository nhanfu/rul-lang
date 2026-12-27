import json
import re
from collections import namedtuple
from pathlib import Path

IDENT, INT, FLOAT, STRING, UNKNOWN = 1, 2, 3, 4, -1
Token = namedtuple("Token", "kind start end line column")
WORDS = json.loads(Path(__file__).with_name("generated.json").read_text())
KINDS = {mark["text"].encode(): mark["kind"] for mark in WORDS["punctuation"]}
END = rb"(?![A-Za-z0-9_])"
MARKS = [re.escape(text) + (END if text[-1:].isalpha() else b"") for text in sorted(KINDS, key=len, reverse=True)]
RULES = [
    ("newline", rb"\n"),
    ("skip", rb"[ \t\r]+|#[^\n]*"),
    ("ident", rb"[A-Za-z_](?:[A-Za-z0-9_]|(?:\.|::)(?=[A-Za-z_]))*|'[A-Za-z_][A-Za-z0-9_]*"),
    ("hex", rb"0[xX][0-9a-fA-F]*"),
    ("float", rb"[0-9]+\.[0-9]+(?:[eE][+-]?[0-9]+)?"),
    ("int", rb"[0-9]+"),
    ("string", rb'"(?:\\[\s\S]|[^"\\\n])*"'),
    ("mark", rb"|".join(MARKS)),
    ("unknown", rb'"[^\n]*|[^\x00-\x7f]+|[\s\S]'),
]
SCAN = re.compile(rb"|".join(rb"(?P<%s>%s)" % (name.encode(), rule) for name, rule in RULES))
FIXED = {"ident": IDENT, "hex": INT, "int": INT, "float": FLOAT, "string": STRING, "unknown": UNKNOWN}


def tokenize(source):
    found, line, start = [], 1, 0
    for m in SCAN.finditer(source):
        rule = m.lastgroup
        if rule == "newline":
            line, start = line + 1, m.end()
        elif rule != "skip":
            kind = KINDS[m[0]] if rule == "mark" else FIXED[rule]
            found.append(Token(kind, m.start(), m.end(), line, m.start() - start + 1))
    found.append(Token(0, len(source), len(source), line, len(source) - start + 1))
    return found
