"""The index of one .rux file and the lookup of a name, for hover and go to definition
(doc/design/tooling-plan.md 4.5 and 4.6). It reads tokens only, so a syntax error further down does not stop it."""
import bisect
from pathlib import Path

import tokens
from source import Source

IDENT = tokens.IDENT
GROUPS = tokens.WORDS["rux"]
BUILTINS = {word: group for group in ("builtin", "ghost", "type") for word in GROUPS.get(group, [])}
MODIFIERS = {"export", "private", "pure", "entry", "spec", "worker", "coro", "kernel", "noreturn", "linear", "opaque", "unique",
             "inline"} | set(GROUPS.get("fn_modifier", [])) | set(GROUPS.get("item_modifier", [])) | set(
    GROUPS.get("struct_modifier", []))
ITEMS = {"fn": "fn", "struct": "struct", "enum": "enum", "const": "const", "arena": "arena", "data": "data",
         "lemma": "fn", "trait": "trait", "record": "struct", "type": "type", "extern": "extern"}


class Item:
    def __init__(self, kind, name, name_at, start, end):
        self.kind, self.name, self.name_at, self.start, self.end = kind, name, name_at, start, end
        self.members = {}  # fields of a struct, members of an enum, names of a data group: name -> token index


class Use:
    def __init__(self, module, qualifier, names, path_tokens):
        self.module, self.qualifier, self.names, self.path_tokens = module, qualifier, names, path_tokens


class Index:
    def __init__(self, path, data=None):
        self.source = Source.__new__(Source)
        path = Path(path)
        if data is None:
            data = path.read_bytes()
        self.path, self.data = path, data
        src = self.source
        src.path, src.data, src.text = path, data, data.decode("utf-8", "replace")
        src.lines = [0] + [i + 1 for i, c in enumerate(src.text) if c == "\n"]
        src.byte_lines = [0] + [i + 1 for i, c in enumerate(data) if c == 10]
        self.tokens = tokens.tokenize(data)
        self.starts = [t.start for t in self.tokens]
        self.words = [data[t.start:t.end].decode("utf-8", "replace") for t in self.tokens]
        self.items, self.uses, self.parts, self.tests = {}, [], [], []
        self._scan()

    # ---- the items of the file

    def _closing(self, i):
        """the index of the bracket that closes the one at token i, or the last token"""
        pairs, depth = {"{": "}", "(": ")", "[": "]"}, []
        for j in range(i, len(self.tokens)):
            w = self.words[j]
            if w in pairs:
                depth.append(pairs[w])
            elif depth and w == depth[-1]:
                depth.pop()
                if not depth:
                    return j
        return len(self.tokens) - 1

    def _body_open(self, i):
        """the `{` that opens the body of the item whose keyword is at i, at depth 0, or None"""
        depth = 0
        for j in range(i + 1, len(self.tokens)):
            w = self.words[j]
            if w in ("(", "["):
                depth += 1
            elif w in (")", "]"):
                depth -= 1
            elif depth == 0 and w == "{":
                return j
            elif depth == 0 and (w in ITEMS and w != "type" or w in MODIFIERS) and self.tokens[j].column == 1:
                return None
        return None

    def _line_end(self, i):
        line = self.tokens[i].line
        j = i
        while j + 1 < len(self.tokens) and self.tokens[j + 1].line == line and self.tokens[j + 1].kind != 0:
            j += 1
        return j

    def _scan(self):
        i, n = 0, len(self.tokens)
        while i < n - 1:
            w = self.words[i]
            if w == "{":
                i = self._closing(i) + 1
                continue
            if w == "use":
                i = self._use(i)
                continue
            if w == "part" and self.tokens[i + 1].kind == IDENT and self.tokens[i].column == 1:
                # the other files of a module (D-N42): their items are the module's
                self.parts.append(self.words[i + 1])
                i += 2
                continue
            if w == "test" and self.tokens[i + 1].kind != IDENT and self.words[i + 1].startswith('"'):
                body = self._body_open(i)
                if body is not None:
                    self.tests.append(Item("fn", self.words[i + 1], i + 1, i, body - 1))
                    i = self._closing(body) + 1
                    continue
            if w in ITEMS:
                i = self._item(i)
                continue
            i += 1

    def _item(self, i):
        w = self.words[i]
        kind = ITEMS[w]
        start = i
        while start > 0 and self.words[start - 1] in MODIFIERS and self.tokens[start - 1].line == self.tokens[i].line:
            start -= 1
        at = i + 1
        if w == "extern":
            # extern "C" fn name(..) ..
            while at < len(self.tokens) - 1 and self.words[at] != "fn" and self.tokens[at].line == self.tokens[i].line:
                at += 1
            at += 1
        if at >= len(self.tokens) or self.tokens[at].kind != IDENT:
            return i + 1
        name = self.words[at]
        if kind == "fn":
            body = self._body_open(i)
            if body is None:
                item = Item(kind, name, at, start, self._line_end(at))
                end = item.end
            else:
                item = Item(kind, name, at, start, body - 1)
                end = self._closing(body)
        elif kind in ("struct", "enum", "trait", "data"):
            body = self._body_open(i)
            if body is None:
                return at + 1
            end = self._closing(body)
            item = Item(kind, name, at, start, end)
            depth = 0
            for j in range(body + 1, end):
                x = self.words[j]
                if x in ("(", "[", "{"):
                    depth += 1
                elif x in (")", "]", "}"):
                    depth -= 1
                elif depth == 0 and self.tokens[j].kind == IDENT:
                    after = self.words[j + 1]
                    if (kind == "struct" and after == ":") or (kind == "data" and after == "=") or (
                            kind == "enum" and self.words[j - 1] in ("{", ",")):
                        item.members.setdefault(x, j)
        else:
            end = self._line_end(at)
            item = Item(kind, name, at, start, end)
        self.items.setdefault(name, item)
        return max(end, at) + 1

    def _use(self, i):
        j = i + 1
        if j >= len(self.tokens) or self.tokens[j].kind != IDENT:
            return j
        path = self.words[j]
        path_tokens = [j]
        qualifier = path.split(".")[-1]
        names = {}
        k = j + 1
        if self.words[k] == "as" and self.tokens[k + 1].kind == IDENT:
            qualifier = self.words[k + 1]
            k += 2
        if self.words[k] == "{":
            end = self._closing(k)
            for m in range(k + 1, end):
                if self.tokens[m].kind == IDENT:
                    names[self.words[m]] = m
            k = end + 1
        self.uses.append(Use(path, qualifier, names, path_tokens))
        return k

    # ---- positions

    def offset(self, line, character):
        """the byte offset of an LSP position (line, UTF-16 character)"""
        text = self.source.text
        if line >= len(self.source.lines):
            return len(self.data)
        begin = self.source.lines[line]
        end = text.find("\n", begin)
        row = text[begin:len(text) if end < 0 else end]
        chars = row.encode("utf-16-le", "replace")[:character * 2].decode("utf-16-le", "replace")
        return len(text[:begin + len(chars)].encode("utf-8", "replace"))

    def token_at(self, offset):
        i = bisect.bisect_right(self.starts, offset) - 1
        if i >= 0 and self.tokens[i].kind == IDENT and offset <= self.tokens[i].end:
            return i
        return None

    def comment_above(self, i):
        """the comment lines directly above the line of token i"""
        lines = self.source.text.split("\n")
        row = self.tokens[i].line - 2
        found = []
        while row >= 0 and lines[row].lstrip().startswith("#"):
            found.append(lines[row].lstrip()[1:].strip())
            row -= 1
        return "\n".join(reversed(found))

    def text(self, first, last):
        return self.data[self.tokens[first].start:self.tokens[last].end].decode("utf-8", "replace")

    # ---- local names

    def function_at(self, i):
        for item in list(self.items.values()) + self.tests:
            if item.kind == "fn" and item.start <= i:
                body = self._body_open(item.name_at - 1)
                if body is not None and i <= self._closing(body):
                    return item, body
        return None, None

    def local(self, name, at):
        """the token that declares the local `name` seen at token `at`, or None"""
        return self.locals(at).get(name)

    def locals(self, at):
        """name -> declaring token of the locals seen at token `at`"""
        item, body = self.function_at(at)
        if item is None:
            return {}
        scopes = [{}]
        open_paren = item.name_at + 1
        while open_paren < body and self.words[open_paren] != "(":
            open_paren += 1
        if open_paren < body:
            for j in range(open_paren + 1, self._closing(open_paren)):
                if self.tokens[j].kind == IDENT and self.words[j + 1] == ":":
                    scopes[0][self.words[j]] = j
        pending = {}
        j = body
        while j <= at:
            w = self.words[j]
            if w == "{":
                scopes.append(pending)
                pending = {}
            elif w == "}":
                if len(scopes) > 1:
                    scopes.pop()
            elif w in ("let", "var") and self.tokens[j + 1].kind == IDENT:
                scopes[-1][self.words[j + 1]] = j + 1
                j += 1
            elif w == "for" and self.tokens[j + 1].kind == IDENT:
                pending[self.words[j + 1]] = j + 1
            elif w.startswith("'") and self.words[j + 1] == ":":
                pending[w] = j
            elif w == "=>" or (w == "=" and self.words[j + 1] == ">"):
                k = j - 1
                if self.words[k] == ")":
                    while k > body and self.words[k] != "(":
                        k -= 1
                        if self.tokens[k].kind == IDENT and self.words[k - 1] in ("(", ","):
                            pending[self.words[k]] = k
            j += 1
        seen = {}
        for scope in scopes:
            seen.update(scope)
        return seen


class Program:
    """The lookup across the file and the modules it uses. `read(path)` gives the Index of a file."""

    def __init__(self, read, search):
        self.read, self.search = read, search

    def module(self, index, path):
        """the file of `use D.F` from the file of `index`: the program's directory, then the libraries"""
        relative = Path(*path.split(".")).with_suffix(".rux")
        here = index.path.parent
        first = [here]
        if len(relative.parts) > 1 and here.name == relative.parts[0]:
            first = [here.parent]
        elif index.path.parent.parent != here and any(u for u in index.uses):
            first = [here, here.parent]
        for folder in first + self.search:
            file = folder / relative
            if file.is_file():
                return file
        return None

    def _in_module(self, index, use, name):
        file = self.module(index, use.module)
        if not file:
            return None
        module = self.read(file)
        for other in [module] + [self.read(f) for f in (self.module(module, part) for part in module.parts) if f]:
            item = other.items.get(name)
            if item is not None and item.kind != "arena":
                return other, item.name_at, item
        return None

    def lookup(self, index, offset):
        """(index of the file, token of the name, item or None) for the name at byte `offset`, a str for a
        built-in word, or None"""
        i = index.token_at(offset)
        if i is None:
            return None
        word, begin = index.words[i], index.tokens[i].start
        cut = offset - begin
        parts, at = [], 0
        for piece in word.replace("::", ".\0").split("."):
            sep = 2 if piece.startswith("\0") else 1
            piece = piece.lstrip("\0")
            parts.append((piece, at))
            at += len(piece.encode()) + sep
        under = 0
        for n, (piece, start) in enumerate(parts):
            if start <= cut:
                under = n
        # 6. on the path of a `use`: the first line of the file
        for use in index.uses:
            if i in use.path_tokens:
                file = self.module(index, use.module)
                return (self.read(file), 0, None) if file else None
        # 1. a local name (the whole token, or the head of a field path)
        head = word.split("::")[0].split(".")[0]
        declared = index.local(head, i)
        if declared is not None and "::" not in word:
            if under == 0 or "." not in word:
                return index, declared, None
            return self._field(index, declared, parts[under][0])
        # 2. an item of the same file whose full name is the token
        item = index.items.get(word)
        if item:
            return index, item.name_at, item
        for file in (self.module(index, part) for part in index.parts):
            other = file and self.read(file)
            if other and word in other.items:
                return other, other.items[word].name_at, other.items[word]
        # 3. a field path a.b whose head is an item
        if "." in word and "::" not in word:
            item = index.items.get(head)
            if item and under == 0:
                return index, item.name_at, item
            if item and parts[under][0] in item.members:
                return index, item.members[parts[under][0]], None
        # 4. a qualified name q::rest
        if "::" in word:
            q, rest = word.split("::", 1)
            for use in index.uses:
                if use.qualifier == q:
                    name = rest.split(".")[0]
                    found = self._in_module(index, use, name)
                    if found and "." in rest and under > 1:
                        member = parts[under][0]
                        if member in found[2].members:
                            return found[0], found[2].members[member], None
                    return found
        # 5. a name from the braces of a `use`: the item, or a prefix
        for use in index.uses:
            for name in use.names:
                if word == name or word.startswith(name + "::") or word.startswith(name + "."):
                    found = self._in_module(index, use, word) or self._in_module(index, use, name)
                    if found and "." in word and under > 0 and parts[under][0] in found[2].members:
                        return found[0], found[2].members[parts[under][0]], None
                    return found
        # 7. a built-in word
        return word if word in BUILTINS else None

    def _field(self, index, declared, field):
        """a field of the struct type of the local declared at token `declared`, when its type is written"""
        type_name = None
        after = index.words[declared + 1]
        if after == ":":
            type_name = index.words[declared + 2]
        elif after == "=" and index.tokens[declared + 2].kind == IDENT:
            type_name = index.words[declared + 2].split(".")[0]
        if not type_name:
            return None
        item = index.items.get(type_name)
        if item and field in item.members:
            return index, item.members[field], None
        for use in index.uses:
            name = type_name.split("::")[-1]
            if type_name in use.names or type_name.startswith(use.qualifier + "::"):
                found = self._in_module(index, use, name)
                if found and field in found[2].members:
                    return found[0], found[2].members[field], None
        return None


def hover_text(found):
    """the Markdown of a lookup result"""
    if isinstance(found, str):
        return "`%s` (built-in %s)" % (found, BUILTINS[found])
    index, at, item = found
    if item is None:
        if at == 0 and index.words[0] != "fn":
            return "`%s`" % index.path.name
        w = index.words[at - 1] if at else ""
        if w in ("let", "var"):
            shown = "%s %s" % (w, index.words[at])
            if index.words[at + 1] == ":":
                shown += ": " + index.words[at + 2]
        elif index.words[at + 1] == ":":
            shown = "%s: %s" % (index.words[at], index.words[at + 2])
        else:
            shown = index.words[at]
        return "```rux\n%s\n```" % shown
    shown = index.text(item.start, item.end)
    comment = index.comment_above(item.start)
    return "```rux\n%s\n```" % shown + ("\n\n" + comment if comment else "")


def place(found):
    """(path, LSP range) of a lookup result that has a place, else None"""
    if found is None or isinstance(found, str):
        return None
    index, at, _ = found
    token = index.tokens[at]
    return index.path, index.source.span(token.start, token.end)
