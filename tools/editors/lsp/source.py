import bisect
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import tokens


class Source:
    def __init__(self, path):
        self.path = Path(path)
        self.data = self.path.read_bytes()
        self.text = self.data.decode("utf-8", "replace")
        self.lines = [0] + [m.end() for m in re.finditer(r"\r\n|\r|\n", self.text)]
        self.byte_lines = [0] + [m.end() for m in re.finditer(rb"\n", self.data)]
        self.tokens = tokens.tokenize(self.data) if self.path.suffix == ".rux" else []
        self.places = {(t.line, t.column): t for t in self.tokens}
        self.firsts = {}
        for token in self.tokens:
            self.firsts.setdefault(token.line, token)

    def position(self, offset):
        at = len(self.data[:offset].decode("utf-8", "replace"))
        line = bisect.bisect_right(self.lines, at) - 1
        before = self.text[self.lines[line]:at]
        return {"line": line, "character": len(before.encode("utf-16-le", "replace")) // 2}

    def span(self, start, end):
        return {"start": self.position(start), "end": self.position(max(start, end))}

    def row(self, line):
        if not 1 <= line <= len(self.byte_lines):
            line = 1
        start = self.byte_lines[line - 1]
        end = self.data.find(b"\n", start)
        end = len(self.data) if end < 0 else end
        words = self.data[start:end]
        return start + len(words) - len(words.lstrip()), start + len(words.rstrip())

    def line_range(self, line):
        first = self.firsts.get(line)
        if first:
            line = bisect.bisect_right(self.byte_lines, first.start)
        start, end = self.row(line)
        return self.span(min(start, end), end)

    def token_range(self, line, column):
        token = self.places.get((line, column))
        if token:
            return self.span(token.start, token.end)
        if not 1 <= line <= len(self.byte_lines):
            return self.line_range(1)
        limit = self.byte_lines[line] if line < len(self.byte_lines) else len(self.data)
        start = min(self.byte_lines[line - 1] + max(column, 1) - 1, limit)
        end = start + 1
        while end < limit and self.data[end] & 0xC0 == 0x80:
            end += 1
        return self.span(start, min(end, limit))
