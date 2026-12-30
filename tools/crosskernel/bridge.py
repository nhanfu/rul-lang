import collections
import re
import sys

TOKEN = re.compile(r"""(?P<space>[ \t\r]+|\#[^\n]*)|(?P<line>\n)|(?P<text>"(?:[^"\\\n]|\\.)*")|(?P<number>[0-9][A-Za-z0-9_.]*)
    |(?P<name>[A-Za-z_][A-Za-z0-9_]*)|(?P<label>'[A-Za-z_][A-Za-z0-9_]*)|(?P<sign><<=|>>=|\.\.|::|->|=>|&&|\|\||==|!=|<=|>=|<<|>>|[-+*/%&|^]=|.)""", re.X)
UNKNOWN_WORDS = {"lease", "spawn", "thread", "coro", "async", "await", "chan", "send", "recv", "struct", "enum", "impl", "trait", "extern",
                 "kernel", "asm", "for", "match", "lemma", "task", "select", "defer", "pub", "type", "parallel", "forall", "move",
                 "unsafe", "where", "nowrap", "proof", "switch", "record", "grad", "tensor", "join", "actor", "yield"}
ITEM_WORDS = {"cap", "use", "region", "arena", "const", "spec", "fn", "entry"}
CLAUSES = ("requires", "ensures", "cost", "cost_min")
CONVERSIONS = {"i64", "u8", "u16", "u32", "i8", "i16", "i32", "u64", "f64"}
HARMLESS = re.compile(r"(sys_\w+|len|i64|u8|u16|u32|u64|i8|i16|i32|f64|old|trap|trap_if|assert|abs|size_of)\Z")
CHANGES = {"=", "+=", "-=", "*=", "/=", "%=", "&=", "|=", "^=", "<<=", ">>="}

Token = collections.namedtuple("Token", "kind text line column start stop")
Obligation = collections.namedtuple("Obligation", "line column what note")

TRUSTED = """still trusted: that an expression became the right product, app argument, cell, or sum of a region
still trusted: the index and the value of each store line, and every store line of a function the bridge does not list
still trusted: the form of each requires, ensures and invariant; every guard and ssa fact; the form of each goal"""


class NotBridged(Exception):
    pass


class Fault(Exception):
    pass


def tokens(source):
    result = []
    line, begin = 1, 0
    for found in TOKEN.finditer(source):
        kind = found.lastgroup
        if kind == "line":
            line, begin = line + 1, found.end()
        elif kind != "space":
            result.append(Token(kind, found.group(), line, found.start() - begin + 1, found.start(), found.end()))
    return result


class Function:
    def __init__(self, name, spec):
        self.name = name
        self.spec = spec
        self.parameters = []
        self.requires = []
        self.ensures = []
        self.cost = []
        self.cost_min = []
        self.body = []


class Program:
    def __init__(self, source):
        self.source = source
        self.tokens = tokens(source)
        self.position = 0
        self.regions = set()
        self.constants = set()
        self.uses = []
        self.functions = {}
        self.ghost = set()
        for token in self.tokens:
            if token.text in UNKNOWN_WORDS and token.kind == "name":
                raise NotBridged("the word " + token.text)
            if token.text in ("::", "."):
                raise NotBridged("the sign " + token.text)
        while self.position < len(self.tokens):
            self.item()

    def take(self):
        if self.position >= len(self.tokens):
            raise NotBridged("the source ends early")
        self.position += 1
        return self.tokens[self.position - 1]

    def expect(self, text):
        if self.take().text != text:
            raise NotBridged("expected " + text)

    def rest_of_line(self, line):
        first = self.position
        while self.position < len(self.tokens) and self.tokens[self.position].line == line:
            self.position += 1
        return self.tokens[first:self.position]

    def item(self):
        token = self.take()
        if token.text not in ITEM_WORDS:
            raise NotBridged("the item " + token.text)
        if token.text in ("cap", "use", "region", "arena", "const"):
            rest = self.rest_of_line(token.line)
            if token.text == "arena" and len(rest) > 2 and rest[2].text == "len":
                raise NotBridged("a columnar arena")
            if token.text == "use":
                if len(rest) != 1:
                    raise NotBridged("a use of a module")
                self.uses.append(rest[0].text)
            elif token.text != "cap":
                (self.regions if token.text in ("region", "arena") else self.constants).add(rest[0].text)
            return
        spec = token.text == "spec"
        if token.text != "fn":
            self.expect("fn")
        function = Function(self.take().text, spec)
        self.expect("(")
        function.parameters = self.typed_names(self.until(")"))
        if self.tokens[self.position].text == "->":
            self.take()
            self.simple_type(self.take())
        if self.tokens[self.position].text not in ("{",) + CLAUSES:
            raise NotBridged("the head of a function")
        while self.tokens[self.position].text in CLAUSES:
            word = self.take().text
            first = self.position
            while self.tokens[self.position].text not in ("{",) + CLAUSES:
                self.take()
            getattr(function, word).append(self.tokens[first:self.position])
        self.expect("{")
        function.body = self.until("}")
        self.functions[function.name] = function
        if spec:
            self.ghost.update(function.body)

    def simple_type(self, token):
        if token.text not in CONVERSIONS:
            raise NotBridged("the type " + token.text)

    def typed_names(self, part):
        names = []
        for first in range(0, len(part), 4):
            group = part[first:first + 4]
            if len(group) < 3 or group[0].kind != "name" or group[1].text != ":" or (len(group) == 4 and group[3].text != ","):
                raise NotBridged("a parameter")
            self.simple_type(group[2])
            names.append(group[0])
        return names

    def until(self, close):
        pairs = {"(": ")", "[": "]", "{": "}"}
        first = self.position
        stack = [close]
        while stack:
            text = self.take().text
            if text in pairs:
                stack.append(pairs[text])
            elif text == stack[-1]:
                stack.pop()
        return self.tokens[first:self.position - 1]

    def text(self, part):
        return " ".join(self.source[part[0].start:part[-1].stop].split())


def closing(part, first):
    pairs = {"(": ")", "[": "]", "{": "}"}
    stack = []
    for index in range(first, len(part)):
        if part[index].text in pairs:
            stack.append(pairs[part[index].text])
        elif stack and part[index].text == stack[-1]:
            stack.pop()
            if not stack:
                return index
    raise NotBridged("brackets")


def parts(clause):
    if not clause:
        raise NotBridged("an empty clause")
    if clause[0].text == "(" and closing(clause, 0) == len(clause) - 1:
        return parts(clause[1:-1])
    pieces, depth, first = [], 0, 0
    for index, token in enumerate(clause):
        if token.text in ("(", "["):
            depth += 1
        elif token.text in (")", "]"):
            depth -= 1
        elif token.text in ("||", "!", "!="):
            raise NotBridged("a clause with " + token.text)
        elif token.text == "&&" and depth == 0:
            pieces.append(clause[first:index])
            first = index + 1
    if pieces:
        return sum(parts(piece) for piece in pieces + [clause[first:]])
    compared = [token.text for token in clause if token.text in ("==", "<", "<=", ">", ">=")]
    if len(compared) != 1:
        raise NotBridged("a clause that is not a comparison")
    return 2 if compared[0] == "==" else 1


class Certificate:
    def __init__(self, text):
        self.specs = {}
        self.stores = []
        self.obligations = []
        place = what = None
        for line in text.split("\n"):
            word, _, rest = line.partition(" ")
            if word == "spec":
                name, *numbers = rest.split(" ")
                self.specs[name] = tuple(int(number) for number in numbers)
            elif word == "store":
                self.stores.append(rest.split(" "))
            elif word == "at":
                found = re.match(r".*:(\d+):(\d+)\Z", rest)
                place = (int(found.group(1)), int(found.group(2))) if found else (0, 0)
            elif word == "what":
                what = rest
            elif word == "note":
                self.obligations.append(Obligation(*place, what, " ".join(rest.split())))

    def count(self, token, what, note=None):
        return sum(1 for item in self.obligations if (item.line, item.column) == (token.line, token.column)
                   and item.what.startswith(what) and (note is None or item.note == note))


def calls(program, part):
    for index, token in enumerate(part[:-1]):
        if token.kind == "name" and part[index + 1].text == "(" and token.text not in ("if", "while", "return", "invariant", "bound"):
            if token.text not in program.functions and not HARMLESS.match(token.text):
                raise NotBridged("a call to " + token.text)
            yield index, token


def check_requires(program, certificate, count):
    for function in program.functions.values():
        for index, token in calls(program, function.body):
            called = program.functions.get(token.text)
            for clause in called.requires if called else ():
                want = parts(clause)
                got = certificate.count(token, "call to `%s` may not meet its requires" % token.text,
                                        "cannot show %s for this argument" % program.text(clause))
                count["calls"] += 1
                if got < want:
                    raise Fault("line %d: the call to %s has %d obligations for a requires of %d parts" % (token.line, token.text, got, want))


def check_ensures(program, certificate, count):
    for function in program.functions.values():
        for clause in function.ensures:
            want = parts(clause)
            for token in function.body:
                if token.text == "return":
                    got = certificate.count(token, "ensures may not hold at this return", "cannot show " + program.text(clause))
                    count["returns"] += 1
                    if got < want:
                        raise Fault("line %d: the return has %d obligations for an ensures of %d parts" % (token.line, got, want))


def loops(function):
    body = function.body
    for index, token in enumerate(body):
        if token.text in ("while", "loop") and token.kind == "name":
            first = index
            clauses = []
            while body[first].text != "{":
                first += 1
            head = body[index:first]
            marks = [place for place, part in enumerate(head) if part.text == "invariant"]
            for number, mark in enumerate(marks):
                stop = marks[number + 1] if number + 1 < len(marks) else len(head)
                clause = head[mark + 1:stop]
                for place, part in enumerate(clause):
                    if part.text in ("@", "iterations"):
                        clause = clause[:place]
                        break
                clauses.append(clause)
            yield token, clauses, body[first + 1:closing(body, first)]


def own_continues(body):
    found, index = [], 0
    while index < len(body):
        if body[index].text in ("while", "loop"):
            while body[index].text != "{":
                index += 1
            index = closing(body, index)
        elif body[index].text == "continue":
            if index + 1 < len(body) and body[index + 1].kind == "label":
                raise NotBridged("a continue with a label")
            found.append(body[index])
        index += 1
    return found


def falls_through(body):
    depth = 0
    last = None
    for index, token in enumerate(body):
        if depth == 0 and token.text in ("return", "break", "continue"):
            following = body[index + 1:index + 2]
            if not following or following[0].text != "if":
                last = index
        depth += {"{": 1, "}": -1}.get(token.text, 0)
    return last is None


def check_invariants(program, certificate, count):
    for function in program.functions.values():
        for token, clauses, body in loops(function):
            if any(part.kind == "label" for part in body) and clauses:
                raise NotBridged("a labelled jump")
            for clause in clauses:
                want = parts(clause)
                note = "cannot show " + program.text(clause)
                entry = certificate.count(token, "loop invariant may not hold on entry", note)
                count["invariants"] += 1
                if entry < want:
                    raise Fault("line %d: the invariant of %d parts has %d obligations on entry" % (token.line, want, entry))
                for way in own_continues(body) + ([token] if falls_through(body) else []):
                    back = certificate.count(way, "loop invariant may not be preserved by the loop body", note)
                    if back < want:
                        raise Fault("line %d: the way back has %d obligations for an invariant of %d parts" % (way.line, back, want))


def accesses(program, part):
    for index, token in enumerate(part[:-1]):
        if token.text in program.regions and part[index + 1].text == "[":
            stop = closing(part, index + 1)
            if [following.text for following in part[stop + 1:stop + 3]] == ["@", "bound"]:
                raise NotBridged("an index with @bound, which only the verifier checks")
            yield index, stop


def check_accesses(program, certificate, count):
    everywhere = [token for token in program.tokens if token not in program.ghost]
    found = [(index, stop) for index, stop in accesses(program, everywhere)]
    for index, stop in found:
        inner = [(other, last) for other, last in found if index < other < stop]
        positions = {(token.line, token.column) for place, token in enumerate(everywhere[index + 2:stop], index + 2)
                     if not any(other + 1 < place < last for other, last in inner)}
        got = sum(1 for item in certificate.obligations if (item.line, item.column) in positions and item.what.startswith("index "))
        count["accesses"] += 1
        if got < 2:
            raise Fault("line %d: the access to %s has %d obligations" % (everywhere[index].line, everywhere[index].text, got))


def number_after(part):
    if len(part) == 2 and part[0].text == "-" and part[1].kind == "number":
        return -int(part[1].text)
    if len(part) == 1 and part[0].kind == "number":
        return int(part[0].text)
    raise NotBridged("a spec fn that is not a recurrence")


def recurrence(function):
    body = function.body
    name, argument = function.name, function.parameters[0].text
    texts = [token.text for token in body]
    bases = {}
    index = 0
    while index < len(body) and texts[index] == "if":
        stop = closing(body, texts.index("{", index))
        first = texts.index("{", index)
        if texts[index + 1:index + 3] != [argument, "=="] or first != index + 4 or texts[first + 1] != "return":
            raise NotBridged("a spec fn that is not a recurrence")
        bases[number_after(body[index + 3:first])] = number_after(body[first + 2:stop])
        index = stop + 1
    if sorted(bases) not in ([0], [0, 1]) or texts[index:index + 1] != ["return"]:
        raise NotBridged("a spec fn that is not a recurrence")
    factors = {1: 0, 2: 0}
    constant = 0
    sign, scale, index = 1, None, index + 1
    while index < len(body):
        text = texts[index]
        if text in ("+", "-"):
            sign = sign if text == "+" else -sign
            index += 1
            continue
        scale = 1
        if body[index].kind == "number":
            scale = int(text)
            index += 1
            if texts[index:index + 1] != ["*"]:
                constant += sign * scale
                sign = 1
                continue
            index += 1
        if texts[index:index + 4] != [name, "(", argument, "-"] or texts[index + 5:index + 6] != [")"]:
            raise NotBridged("a spec fn that is not a recurrence")
        step = int(texts[index + 4])
        if step not in factors:
            raise NotBridged("a spec fn that is not a recurrence")
        factors[step] += sign * scale
        index += 6
        if texts[index:index + 1] == ["*"]:
            raise NotBridged("a spec fn that is not a recurrence")
        sign = 1
    first = bases[0]
    second = bases[1] if 1 in bases else factors[1] * first + constant
    if 1 not in bases and factors[2]:
        raise NotBridged("a spec fn that is not a recurrence")
    return factors[1], factors[2], constant, first, second


def check_specs(program, certificate, count):
    for function in program.functions.values():
        if function.spec:
            want = recurrence(function)
            got = certificate.specs.get(function.name)
            count["spec functions"] += 1
            if got != want:
                raise Fault("the spec fn %s is %s in the source and %s in the certificate" % (function.name, want, got))


def stores_of(program, function):
    body = function.body
    result = []
    simple = True
    for index, stop in accesses(program, body):
        if stop + 1 < len(body) and body[stop + 1].text in CHANGES:
            inner = body[index + 2:stop]
            simple = simple and len(inner) == 1 and inner[0].kind in ("name", "number")
            result.append(body[index].text)
    if result:
        if not simple:
            raise NotBridged("a store at a computed index")
        for token in body:
            if token.text in ("if", "while", "loop", "&&", "||"):
                raise NotBridged("a store in a function with a branch or a loop")
        for index, token in calls(program, body):
            if token.text not in CONVERSIONS:
                raise NotBridged("a store in a function with a call")
    return result


def check_stores(program, certificate, count):
    want = []
    for function in program.functions.values():
        want += [(function.name, name) for name in stores_of(program, function)]
    got = [store[0] for store in certificate.stores]
    count["stores"] += len(want)
    if got != [name for owner, name in want]:
        raise Fault("the source stores to %s and the certificate to %s" % ([name for owner, name in want], got))
    last = {}
    for (owner, name), store in zip(want, certificate.stores):
        before, after = int(store[1]), int(store[2])
        if (owner, name) in last and last[owner, name] != before:
            raise Fault("the chain of stores to %s in %s has a gap" % (name, owner))
        last[owner, name] = after


CHECKS = {"requires": check_requires, "ensures": check_ensures, "invariants": check_invariants, "accesses": check_accesses,
          "spec": check_specs, "stores": check_stores}


def readable(source):
    try:
        program = Program(source)
        for function in program.functions.values():
            for index, token in calls(program, function.body):
                pass
    except (NotBridged, IndexError):
        return False
    return True


def bridge(source, certificate):
    count = collections.Counter()
    result = {}
    try:
        program = Program(source)
        for function in program.functions.values():
            for index, token in calls(program, function.body):
                pass
    except (NotBridged, IndexError) as reason:
        return {name: "not bridged: %s" % reason for name in CHECKS}, count
    text = Certificate(certificate)
    for name, check in CHECKS.items():
        try:
            own = collections.Counter()
            check(program, text, own)
            result[name] = "ok"
            count += own
        except (NotBridged, IndexError, ValueError) as reason:
            result[name] = "not bridged: %s" % reason
        except Fault as fault:
            result[name] = "FAIL " + str(fault)
    return result, count


def main():
    if len(sys.argv) != 3:
        sys.stderr.write("usage: bridge.py SOURCE.rux CERTIFICATE.oblig\n")
        return 2
    with open(sys.argv[1], encoding="latin-1") as handle:
        source = handle.read()
    with open(sys.argv[2], encoding="latin-1") as handle:
        certificate = handle.read()
    result, count = bridge(source, certificate)
    for name, text in result.items():
        print("%s: %s" % (name, text))
    print(TRUSTED)
    return 1 if any(text.startswith("FAIL") for text in result.values()) else 0


if __name__ == "__main__":
    sys.exit(main())
