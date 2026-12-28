import collections
import functools
import os
import random
import re
import sys

import check
from bridge import CHANGES, CONVERSIONS, Fault, NotBridged, tokens

LEVELS = [("||",), ("&&",), ("<", "<=", ">", ">=", "==", "!="), ("|",), ("^",), ("&",), ("<<", ">>"), ("+", "-"), ("*", "/", "%")]
LEVEL = {sign: level for level, signs in enumerate(LEVELS) for sign in signs}
ARITHMETIC = LEVEL["|"]
FREE = re.compile(r"(len|truncate_\w+|%s)\Z" % "|".join(sorted(CONVERSIONS)))
GHOST = {"imath::min": 2, "imath::max": 2, "imath::ilog2": 1, "imath::pow2": 1}
HEAD_WORDS = ("requires", "ensures", "cost", "cost_min")
BOUNDS = ("cost", "cost_min")
LOOP_WORDS = ("iterations", "invariant")
STATEMENTS = ("let", "var", "if", "switch", "while", "loop", "break", "continue", "return")
WORDS = set(HEAD_WORDS + LOOP_WORDS + STATEMENTS) | {
    "else", "for", "match", "lease", "spawn", "join", "defer", "asm", "call", "fn", "struct", "record", "enum", "region", "arena", "const", "use",
    "module", "unsafe", "nowrap", "move", "send", "recv", "yield", "await", "in", "as", "select", "task", "proof", "trap", "assert"}
UNREAD = re.compile(r"'index'|'call', '(?!imath::)")
POWER_LIMIT, SAMPLES, FEWEST = 4000, 60, 8


Unknown, Unusable = type("Unknown", (Exception,), {}), type("Unusable", (Exception,), {})


class Function:
    def __init__(self, name, module):
        self.name, self.module, self.place = name, module, ""
        self.parameters, self.types, self.definitions = [], [], {}
        self.clauses = {word: [] for word in HEAD_WORDS}
        self.depth, self.body, self.fault = ("number", 0), None, None

    def block_name(self):
        return self.place + "$" + self.name if self.place else self.name


class Node:
    def __init__(self, steps=0):
        self.steps = steps
        self.kids = {"alt": [], "loop": [], "iter": [], "call": [], "self": []}

    def add(self, other):
        self.steps += other.steps
        for kind, kids in other.kids.items():
            self.kids[kind] += kids
        return self


class Reader:
    def __init__(self, part, function, least=False):
        self.part, self.function, self.position, self.least = part, function, 0, least
        self.values, self.written, self.places = {}, [], {}
        self.nest, self.loops, self.returned = 0, 0, False

    def stop(self, what):
        raise NotBridged("line %d: %s" % (self.part[min(self.position, len(self.part)) - 1].line, what))

    def text(self):
        return self.part[self.position].text if self.position < len(self.part) else None

    def take(self, wanted=None):
        token = self.part[self.position] if self.position < len(self.part) else self.stop("the text ends early")
        if wanted is not None and token.text != wanted:
            self.stop("expected %s, found %s" % (wanted, token.text))
        self.position += 1
        return token

    def name(self):
        token = self.take()
        if token.kind != "name" or token.text in WORDS:
            self.stop(token.text)
        return token.text

    def same_line(self):
        return self.position < len(self.part) and self.part[self.position].line == self.part[self.position - 1].line

    def expression(self, level=0):
        if level == len(LEVELS):
            return self.unary()
        left = self.expression(level + 1)
        while True:
            if LEVEL.get(self.text()) != level:
                return left
            if not self.same_line():
                self.stop("the next line begins with " + self.text())
            left = ("sign", self.take().text, left, self.expression(level + 1))

    def unary(self):
        if self.text() in ("-", "!"):
            sign = self.take().text
            return ("unary", sign, self.unary())
        return self.primary()

    def arguments(self, close):
        result = []
        while self.text() != close:
            result.append(self.expression())
            if self.text() != close:
                self.take(",")
        self.take(close)
        return result

    def primary(self):
        token = self.take()
        if token.text == "(":
            value = self.expression()
            self.take(")")
        elif token.kind == "number" and re.match(r"([0-9]+|0x[0-9a-fA-F]+)\Z", token.text):
            value = ("number", int(token.text, 16 if token.text[1:2] == "x" else 10))
        elif token.kind == "name" and token.text not in WORDS:
            value = ("name", token.text)
            if self.text() == "::":
                self.take()
                value = ("name", token.text + "::" + self.name())
            if self.text() in ("(", "[") and self.same_line():
                called = self.take().text == "("
                value = ("call" if called else "index", value[1], self.arguments(")" if called else "]"))
        else:
            self.stop("the text " + token.text)
        if self.text() in ("(", "[", ".", "?"):
            self.stop("the text %s after a value" % self.text())
        return value

    def block(self):
        self.take("{")
        self.nest += 1
        node = Node()
        while self.text() != "}":
            if self.text() == ";":
                self.take()
            else:
                if self.least and self.returned:
                    raise Fault("a function with cost_min returns before its last statement")
                node.add(self.statement())
                if self.same_line() and self.text() not in (";", "}"):
                    self.stop("the text %s after a statement" % self.text())
        self.take("}")
        self.nest -= 1
        return node

    def statement(self):
        if self.part[self.position].kind == "label":
            self.take()
            self.take(":")
            if self.text() not in ("while", "loop"):
                self.stop("a label")
        word = self.text()
        if word == "{":
            return self.block()
        if word in STATEMENTS:
            self.take()
            return getattr(self, "statement_" + word)()
        target = self.primary()
        node = Node(1)
        changed = self.text() in CHANGES and self.same_line()
        sign = self.text()
        if changed == (target[0] == "call"):
            self.stop("a statement that is not an assignment or a call")
        if changed:
            self.take()
            self.function.definitions.setdefault(target[1], []).append(None)
            value = self.expression()
            self.assign(target[1], value if sign == "=" else ("sign", sign[:-1], ("name", target[1]), value))
            node.add(self.calls(value))
        return node.add(self.calls(target))

    def assign(self, name, value):
        self.values[name] = value
        self.written.append((name, value))
        self.places[name] = self.nest

    def forget(self, start):
        for name, value in self.written[start:]:
            self.values[name] = None

    def exact(self, name, condition, start, inner):
        steps = [value for changed, value in inner if changed == name]
        if (condition[:2] != ("sign", "<") or name is None or not self.fixed(start) or self.places.get(name) != self.nest + 1
                or steps != [("sign", "+", ("name", name), ("number", 1))]):
            raise Fault("a function with cost_min has a loop that does not count from a constant to a bound in steps of 1")
        return name, ("sign", "-", condition[3], start)

    def fixed(self, value):
        if value and value[:2] == ("unary", "-"):
            return self.fixed(value[2])
        return bool(value) and (value[0] == "number" or value[0] == "name" and value[1] not in {*self.function.definitions, *self.function.parameters})

    def statement_let(self):
        name = self.name()
        if self.text() == ":":
            self.take()
            self.name()
        self.take("=")
        self.function.definitions.setdefault(name, []).append(self.expression())
        self.assign(name, self.function.definitions[name][-1])
        return Node(1).add(self.calls(self.function.definitions[name][-1]))

    statement_var = statement_let

    def statement_if(self):
        node = Node(1).add(self.calls(self.expression()))
        start, before = len(self.written), self.returned
        first, second = self.block(), Node()
        after, self.returned = self.returned, before
        if self.text() == "else":
            self.take()
            second = self.statement() if self.text() == "if" else self.block()
        self.returned |= after
        self.forget(start)
        node.kids["alt"].append((first, second))
        return node

    def label(self):
        if self.part[self.position + 1].text != ".":
            self.expression()
            return
        self.name()
        self.take()
        self.name()
        if self.text() == "(":
            self.take()
            while self.text() != ")":
                self.function.definitions.setdefault(self.name(), []).extend((None, None))
                if self.text() != ")":
                    self.take(",")
            self.take()

    def statement_switch(self):
        node = Node(1).add(self.calls(self.expression()))
        arms, other = [], None
        start, before, after = len(self.written), self.returned, False
        self.take("{")
        while self.text() != "}":
            self.returned = before
            if other is not None:
                self.stop("an arm after else")
            last = self.text() == "else"
            if last:
                self.take()
            else:
                self.label()
            self.take("=>")
            body = self.block()
            after |= self.returned
            if last:
                other = body
            else:
                arms.append(body)
        self.take("}")
        self.returned = before or after
        self.forget(start)
        rest = other or Node()
        for arm in reversed(arms):
            choice = Node()
            choice.kids["alt"].append((arm, rest))
            rest = choice
        return node.add(rest)

    def statement_while(self):
        return self.statement_loop(self.expression())

    def statement_loop(self, condition=("name", "true")):
        bound = count = None
        while self.text() != "{":
            word = self.take().text
            if word == "@" and bound is None:
                self.take("bound")
                self.take("(")
                bound = self.expression()
                self.take(")")
            elif word == "iterations" and count is None:
                count = self.name()
                self.take("<=")
                count = count, self.expression(ARITHMETIC)
            elif word == "invariant":
                self.expression()
            else:
                self.stop("the text %s in the head of a loop" % word)
        if bound is None:
            self.stop("a loop without @bound")
        outer = self.calls(condition)
        before = {name: len(values) for name, values in self.function.definitions.items()}
        name = condition[2][1] if condition[0] == "sign" and condition[2][0] == "name" else None
        first, start = len(self.written), self.values.get(name)
        self.loops += 1
        inner = self.calls(condition).add(self.block())
        self.loops -= 1
        if self.least:
            count = self.exact(name, condition, start, self.written[first:])
        self.forget(first)
        if count and any("('name', '%s')" % name in repr(count[1]) for name, values in self.function.definitions.items() if len(values) > before.get(name, 0)):
            if self.least:
                raise Fault("a loop changes its bound")
            self.stop("the loop changes a variable in the bound of its iterations")
        outer.kids["iter" if count else "loop"].append((*count, inner) if count else (bound, inner))
        return outer

    def statement_break(self):
        if self.least:
            raise Fault("a function with cost_min leaves a loop early")
        if self.same_line() and self.part[self.position].kind == "label":
            self.take()
        if self.same_line() and self.text() == "if":
            self.take()
            return Node(1).add(self.calls(self.expression()))
        return Node(1)

    statement_continue = statement_break

    def statement_return(self):
        if self.least and self.loops:
            raise Fault("a function with cost_min returns in a loop")
        self.returned = True
        if self.same_line() and self.text() not in ("}", ";"):
            return Node(1).add(self.calls(self.expression()))
        return Node(1)

    def calls(self, value):
        node = Node()
        kind = value[0]
        if kind == "sign":
            node.add(self.calls(value[2])).add(self.calls(value[3]))
        elif kind == "unary":
            node.add(self.calls(value[2]))
        elif kind in ("call", "index"):
            for argument in value[2]:
                node.add(self.calls(argument))
            if kind == "call" and not FREE.match(value[1]):
                node.kids["call"].append((value[1], value[2]))
        return node


class Source:
    def __init__(self, path):
        self.functions, self.constants = {}, {}
        self.modules, self.missing, self.seen, self.places = set(), set(), set(), {}
        self.root = os.path.dirname(os.path.abspath(path))
        with open(path, encoding="latin-1") as handle:
            self.read(handle.read(), "")
        if self.places:
            self.places[""] = "program"
        for function in self.functions.values():
            function.place = self.places.get(function.module, function.module)

    def read(self, text, module):
        part = tokens(text)
        depth, index = 0, 0
        while index < len(part):
            word = part[index].text
            depth += (word in ("{", "(", "[")) - (word in ("}", ")", "]"))
            if depth == 0 and word == "fn":
                index = self.head(part, index, module)
                continue
            if depth == 0 and word in ("use", "const"):
                getattr(self, word)(part, index, module)
            index += 1

    def use(self, part, index, module):
        words = [token.text for token in part[index + 1:index + 20] if token.line == part[index].line and token.text != "."]
        path = os.path.join(self.root, *words) + ".rux"
        self.modules.update(words[-1:])
        if len(words) < 2 or path in self.seen:
            return
        self.seen.add(path)
        if self.places.setdefault(words[-1], "$".join(words)) != "$".join(words):
            raise NotBridged("two modules named " + words[-1])
        if os.path.exists(path):
            with open(path, encoding="latin-1") as handle:
                self.read(handle.read(), words[-1])
        else:
            self.missing.add("$".join(words))

    def const(self, part, index, module):
        words = [token.text for token in part[index + 1:index + 30] if token.line == part[index].line]
        found = re.match(r"(\w+) = (- )?(\d+)\Z", " ".join(words))
        if found and (module, words[0]) not in self.constants:
            self.constants[module, words[0]] = int(found.group(3)) * (-1 if found.group(2) else 1)
        elif words:
            self.constants[module, words[0]] = None

    def head(self, part, index, module):
        before = [token.text for token in part[:index] if token.line == part[index].line]
        reader = Reader(part, None)
        reader.position = index + 1
        name = reader.take().text
        while reader.text() == "::":
            reader.take()
            name += "::" + reader.take().text
        function = Function(name, module)
        key = module, name
        if key in self.functions:
            function.fault = "two functions with this name"
        self.functions[key] = function
        if "extern" in before:
            function.fault = "a foreign function"
            return reader.position
        if set(before) - {"entry", "export"}:
            function.fault = "a function with the word " + before[0]
        try:
            self.signature(reader, function)
        except NotBridged as reason:
            function.fault = function.fault or str(reason)
        while reader.text() not in ("{", None):
            word = reader.take().text
            if word in BOUNDS:
                function.clauses[word].append(None)
        first, depth = reader.position, 0
        while reader.text() is not None:
            word = reader.take().text
            depth += (word == "{") - (word == "}")
            if depth == 0:
                break
        function.body = part[first:reader.position]
        return reader.position

    def signature(self, reader, function):
        reader.take("(")
        while reader.text() != ")":
            function.parameters.append(reader.name())
            reader.take(":")
            function.types.append(reader.name())
            if reader.text() != ")":
                reader.take(",")
        reader.take(")")
        if reader.text() == "->":
            reader.take()
            reader.name()
        while reader.text() != "{":
            word = reader.take().text
            if word in HEAD_WORDS:
                function.clauses[word].append(reader.expression())
            elif word == "@":
                reader.take("depth")
                reader.take("(")
                function.depth = reader.expression()
                reader.take(")")
            else:
                reader.stop("the text %s in the head of a function" % word)


def constants(source, function):
    def find(name):
        module, mark, short = name.rpartition("::")
        value = source.constants.get((module if mark else function.module, short))
        if value is None:
            raise Unknown(name)
        return value

    return find


def number(source, function, value):
    try:
        return evaluated(value, constants(source, function))
    except (Unknown, Unusable):
        raise NotBridged("a bound that is not a constant")


def divided(left, right):
    if right == 0:
        raise Unusable
    quotient = abs(left) // abs(right)
    return quotient if (left < 0) == (right < 0) else -quotient


SIGNS = {"+": lambda a, b: a + b, "-": lambda a, b: a - b, "*": lambda a, b: a * b, "/": divided, "%": lambda a, b: a - b * divided(a, b),
         "<": lambda a, b: a < b, "<=": lambda a, b: a <= b, ">": lambda a, b: a > b, ">=": lambda a, b: a >= b, "==": lambda a, b: a == b,
         "!=": lambda a, b: a != b, "&&": lambda a, b: a and b, "||": lambda a, b: a or b, "&": lambda a, b: a & b, "|": lambda a, b: a | b,
         "^": lambda a, b: a ^ b}


def ghost(name, values):
    if len(values) != GHOST[name]:
        raise Unknown(name)
    if name in ("imath::min", "imath::max"):
        return min(values) if name == "imath::min" else max(values)
    if values[0] < (name == "imath::ilog2") or name == "imath::pow2" and values[0] > POWER_LIMIT:
        raise Unusable
    return values[0].bit_length() - 1 if name == "imath::ilog2" else 1 << values[0]


def evaluated(value, find):
    kind = value[0]
    if kind == "number":
        return value[1]
    if kind == "name":
        return {"true": True, "false": False}[value[1]] if value[1] in ("true", "false") else find(value[1])
    if kind == "unary":
        inner = evaluated(value[2], find)
        return -inner if value[1] == "-" else not inner
    if kind == "sign" and value[1] in SIGNS:
        return SIGNS[value[1]](evaluated(value[2], find), evaluated(value[3], find))
    if kind == "call" and value[1] in GHOST:
        return ghost(value[1], [evaluated(argument, find) for argument in value[2]])
    raise Unknown(kind)


class Point:
    def __init__(self, bridge, values):
        self.bridge = bridge
        self.source = dict(values)
        self.names = dict(zip(bridge.block.parameters, (values[name] for name in bridge.function.parameters)))
        self.outside = constants(bridge.source, bridge.function)

    def find(self, name):
        if name not in self.source:
            definitions = self.bridge.function.definitions.get(name, [])
            if not definitions:
                return self.outside(name)
            if len(definitions) > 1:
                raise Unknown(name)
            self.source[name] = random.Random("%s %s" % (name, sorted(self.names.items()))).randint(-99, 999)
            try:
                self.source[name] = evaluated(definitions[0], self.find)
            except Unknown:
                pass
        return self.source[name]

    def written(self, value, closed):
        return value[1] + sum(factor * self.meaning(name, closed) for name, factor in value[0])

    def meaning(self, name, closed):
        file = self.bridge.file
        if name in self.names:
            return self.names[name]
        if name in file.monos:
            left, right = file.monos[name]
            return self.meaning(left, closed) * self.meaning(right, closed)
        if name in file.ghosts:
            kind, forms = file.ghosts[name]
            return ghost("imath::" + kind, [self.written(form, closed) for form in forms])
        if name in file.apps:
            function, argument = file.apps[name]
            return self.recurrence(function, self.written(argument, closed))
        base, mark, version = name.rpartition("#")
        if closed or name in file.cells or name in file.rapps or not mark or base in self.bridge.function.parameters:
            raise Unknown(name)
        if len(self.bridge.function.definitions.get(base, [])) != 1:
            raise Unknown(name)
        return self.find(base)

    def recurrence(self, name, argument):
        if not 0 <= argument <= POWER_LIMIT:
            raise Unusable
        first, second, constant, value, following = next(spec[1:] for spec in self.bridge.file.specs if spec[0] == name)
        for step in range(argument):
            value, following = following, first * following + second * value + constant
        return value


def conjuncts(value):
    return conjuncts(value[2]) + conjuncts(value[3]) if value[:2] == ("sign", "&&") else [value]


def plain(value, known):
    kind = value[0]
    return (kind == "number" or kind == "name" and known(value[1]) or kind == "unary" and value[1] == "-" and plain(value[2], known)
            or kind == "sign" and value[1] in ("+", "-", "*") and plain(value[2], known) and plain(value[3], known)
            or kind == "call" and value[1] in GHOST and all(plain(argument, known) for argument in value[2]))


class Bridge:
    def __init__(self, source, function, file, block):
        self.source, self.function, self.file, self.block = source, function, file, block
        self.unclear, self.trusted = None, set()
        self.word = BOUNDS[block.least]

    def run(self):
        function = self.function
        if set(function.types) - {"i64", "u8"} or len(function.clauses[self.word]) != 1:
            raise NotBridged("more than one cost clause, or a parameter that is not i64 or u8")
        if any(short in GHOST for module, short in self.source.functions) or "math" in self.source.modules:
            raise NotBridged("a function of the program may have the name of a ghost function")
        function.definitions = {}
        reader = Reader(function.body, function, self.block.least)
        tree = reader.block()
        if set(function.definitions) & set(function.parameters):
            raise NotBridged("a parameter that is changed or hidden")
        self.resolve(tree)
        got = [name.rpartition("#") for name in self.block.parameters]
        if [base for base, mark, version in got] != function.parameters or not all(version.isdigit() for base, mark, version in got):
            raise Fault("the parameters are `%s` in the source and `%s` in the certificate" % (
                " ".join(function.parameters), " ".join(self.block.parameters)))
        depth = 0 if self.block.least else number(self.source, function, function.depth)
        if depth != self.block.depth:
            raise Fault("@depth is %d in the source and %d in the certificate" % (depth, self.block.depth))
        written = self.certificate_tree()
        self.points = list(self.samples())
        verdict = self.compared(function.clauses[self.word][0], self.block.clause, True)
        if verdict != "same":
            raise (Fault if verdict == "differs" else NotBridged)("the clause: its value in the certificate " + verdict)
        reason = self.difference(tree, written)
        if reason:
            raise Fault(reason)
        self.closed_hyps()
        if self.unclear:
            raise NotBridged(self.unclear)

    def resolve(self, node):
        calls, node.kids["call"] = node.kids["call"], []
        for name, arguments in calls:
            module, mark, short = name.rpartition("::")
            called = self.source.functions.get((module if mark else self.function.module, short))
            if called is None or called.fault == "a foreign function":
                raise NotBridged("a call to " + name)
            if self.block.least and called is self.function:
                raise Fault("a function with cost_min calls itself")
            if self.block.least and not called.clauses["cost_min"]:
                continue
            if called is self.function:
                node.kids["self"].append(())
            else:
                node.kids["call"].append((called.block_name(), arguments))
        node.kids["loop"] = [(number(self.source, self.function, bound), body) for bound, body in node.kids["loop"]]
        for inner in [inner for kids in node.kids.values() for kid in kids for inner in kid if isinstance(inner, Node)]:
            self.resolve(inner)

    def certificate_tree(self):
        nodes, used = [None], [self.block.total[0]]
        for kind, *words in self.block.parts:
            count = {"seq": 2, "alt": 2, "loop": 1, "iter": 1}.get(kind, 0)
            used += words[:count]
            inner = [nodes[place] for place in words[:count]]
            node = inner[0].add(inner[1]) if kind == "seq" else Node(int(kind == "one"))
            if kind in node.kids:
                node.kids[kind].append({"alt": inner, "loop": words[1:] + inner, "iter": words[1:2] + words[4:] + inner,
                                        "call": (words[0], words[3:-1]) if kind == "call" else (), "self": ()}[kind])
            nodes.append(node)
        if sorted(used) != list(range(1, len(nodes))):
            raise Fault("a part of the certificate is not used exactly once")
        return nodes[self.block.total[0]]

    def literals(self):
        found = {0, 1, 2, *map(int, re.findall(r"'number', (\d+)", repr(self.function.clauses)))}
        return sorted({sign * value + step for value in found for sign in (1, -1) for step in (-1, 0, 1)})

    def samples(self):
        chance = random.Random(self.function.name)
        literals = self.literals()
        for index in range(SAMPLES * 20):
            values = {}
            for name, kind in zip(self.function.parameters, self.function.types):
                way = chance.randrange(4)
                value = chance.choice(literals) if way == 0 else chance.randint(0, 40) if way == 1 else chance.randint(*sorted((-3, literals[-1])))
                value = chance.choice((1, 1, 1, -1)) * chance.randint(0, 2 ** chance.randint(1, 22)) if way == 3 else value
                values[name] = value % 256 if kind == "u8" else value
            yield Point(self, values)

    def compared(self, value, form, closed):
        same = 0
        for point in self.points:
            try:
                if evaluated(value, point.find) != point.written(form, closed):
                    return "differs"
                same += 1
            except Unusable:
                continue
            except Unknown:
                return "unknown"
            if same == SAMPLES:
                break
        return "same" if same >= FEWEST else "unknown"

    @functools.lru_cache(None)
    def difference(self, left, right):
        for what, first, second in [("steps", left.steps, right.steps)] + [
                (word, len(left.kids[kind]), len(right.kids[kind])) for kind, word in (
                    ("alt", "branches"), ("loop", "loops with @bound"), ("iter", "loops with iterations"), ("call", "calls"), ("self", "calls to itself"))]:
            if first != second:
                return "%s: %d in the source and %d in the certificate" % (what, first, second)
        for kind in ("alt", "loop", "iter", "call"):
            reason = self.matched(kind, left.kids[kind], right.kids[kind])
            if reason:
                return reason

    def matched(self, kind, left, right):
        compare = getattr(self, "kid_" + kind)
        owner = {}

        def place(index, tried):
            for other in range(len(right)):
                if other not in tried and compare(left[index], right[other]) is None:
                    tried.add(other)
                    if other not in owner or place(owner[other], tried):
                        owner[other] = index
                        return True
            return False

        for index in range(len(left)):
            if not place(index, set()):
                free = [other for other in range(len(right)) if other not in owner]
                return compare(left[index], right[free[0]]) or "the parts of the kind %s differ" % kind
        return None

    def kid_alt(self, left, right):
        straight = self.difference(left[0], right[0]) or self.difference(left[1], right[1])
        if straight and not (self.difference(left[0], right[1]) or self.difference(left[1], right[0])):
            return None
        return straight and "in a branch: " + straight

    def kid_loop(self, left, right):
        if left[0] != right[0]:
            return "a loop has @bound(%d) in the source and %d in the certificate" % (left[0], right[0])
        inner = self.difference(left[1], right[1])
        return inner and "in a loop: " + inner

    def kid_iter(self, left, right):
        if right[0].rpartition("#")[0] != left[0]:
            return "a loop counts with %s in the source and with %s in the certificate" % (left[0], right[0])
        verdict = self.compared(left[1], right[1], True) if plain(left[1], self.over) else "trusted"
        if verdict == "differs":
            return "the bound of iterations %s has another value in the certificate" % left[0]
        if verdict == "unknown":
            self.unclear = "the bound of iterations %s cannot be evaluated" % left[0]
        self.trusted.update(["the bound %s of iterations %s, not over the parameters" % (check.show(right[1]), left[0])] * (verdict == "trusted"))
        inner = self.difference(left[2], right[2])
        return inner and "in a loop: " + inner

    def over(self, name):
        found = self.function.definitions.get(name, [])
        return name in self.function.parameters or not found or len(found) == 1 and found[0] is not None and plain(found[0], self.over)

    def kid_call(self, left, right):
        if left[0] != right[0]:
            return "a call to %s in the source and to %s in the certificate" % (left[0], right[0])
        if len(left[1]) != len(right[1]):
            return "a call to %s has another number of arguments" % left[0]
        for place, (value, form) in enumerate(zip(left[1], right[1]), 1):
            if place not in self.counted(left[0]) and not self.readable(form):
                continue
            verdict = self.compared(value, form, False)
            if verdict == "differs":
                return "argument %d of a call to %s has another value in the certificate" % (place, left[0])
            if verdict == "unknown" and plain(value, self.function.parameters.__contains__):
                self.unclear = "argument %d of a call to %s cannot be evaluated" % (place, left[0])
        return None

    def counted(self, name):
        called = next(function for function in self.source.functions.values() if function.block_name() == name)
        clause = repr(called.clauses[self.word])
        return {place for place, parameter in enumerate(called.parameters, 1) if "('name', '%s')" % parameter in clause}

    def readable(self, form):
        try:
            self.points[0].written(form, False)
        except Unknown:
            return False
        except Unusable:
            pass
        return True

    def closed_hyps(self):
        numbers = {self.block.total[1]}
        for kind, *words in self.block.parts:
            numbers.update({"alt": words[2:4], "iter": words[2:3], "call": words[2:3]}.get(kind, ()))
        hyps = {value for index in numbers for tag, value in self.file.obligations[index - 1].hyps if tag == "req"}
        requires = [piece for clause in self.function.clauses["requires"] for piece in conjuncts(clause)]
        met, read = 0, [piece for piece in requires if not UNREAD.search(repr(piece))]
        for point in self.points if hyps else ():
            try:
                if all(evaluated(piece, point.find) for piece in read):
                    wrong = [value for value in hyps if point.written(value, True) < 0]
                    if wrong:
                        raise (Fault if read == requires else NotBridged)("the requires do not give the fact %s of an obligation for the cost" % check.show(wrong[0]))
                    met += 1
            except Unusable:
                continue
            except Unknown as name:
                raise NotBridged("the requires and the facts of the obligations for the cost cannot be compared: %s" % name)
        if hyps and met < FEWEST:
            raise NotBridged("too few values were found that meet the requires")


def results(path, certificate):
    source = Source(path)
    try:
        file, fault = check.Reader(certificate).read(), None
    except check.Stop as stop:
        file, fault = check.File(), "the certificate cannot be read: %s" % stop.condition
    blocks = collections.defaultdict(list)
    for block in file.blocks:
        blocks[block.least, block.name].append(block)
    for function, least in [(function, least) for function in source.functions.values() for least in (False, True)]:
        if not function.clauses[BOUNDS[least]]:
            continue
        name = "min " * least + function.block_name()
        found = blocks.pop((least, function.block_name()), [])
        if function.module and not found:
            continue
        try:
            if fault or function.fault:
                raise NotBridged(fault or function.fault)
            if len(found) != 1:
                raise Fault("%d cost blocks in the certificate" % len(found))
            bridge = Bridge(source, function, file, found[0])
            bridge.run()
            sys.stderr.write("".join("%s: trusted: %s\n" % (name, text) for text in sorted(bridge.trusted)))
            yield name, "ok"
        except (NotBridged, RecursionError) as reason:
            yield name, "not bridged: %s" % (reason or "the text is nested too deep")
        except Fault as reason:
            yield name, "FAIL %s" % reason
    for least, name in blocks:
        module = name.rpartition("$")[0]
        yield name, "not bridged: the module %s was not found" % module if module in source.missing else "FAIL no function with this cost clause in the source"


def main():
    if len(sys.argv) != 3:
        sys.stderr.write("usage: bridge_cost.py SOURCE.rux CERTIFICATE.oblig\n")
        return 2
    sys.setrecursionlimit(5000)
    with open(sys.argv[2], "rb") as handle:
        found = list(results(sys.argv[1], handle.read()))
    print("".join("%s: %s\n" % line for line in found), end="")
    return 1 if any(text.startswith("FAIL") for name, text in found) else 0


if __name__ == "__main__":
    sys.exit(main())
