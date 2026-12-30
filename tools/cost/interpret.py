import collections
import itertools
import os
import random
import re
import sys
import time

LEXEME = re.compile(r"\s*(?:#[^\n]*\s*)*(?:(0x[0-9a-fA-F]+|[0-9]+)|('?[A-Za-z_]\w*(?:::[A-Za-z_]\w*)*)|(\"(?:[^\"\\]|\\.)*\")|"
                    r"(<<=|>>=|->|=>|&&|\|\||<<|>>|[-+*/%&|^=!<>]=|.))", re.S)
BINDING = {"||": 1, "&&": 2, "<": 3, "<=": 3, ">": 3, ">=": 3, "==": 3, "!=": 3, "|": 4, "^": 5, "&": 6, "<<": 7, ">>": 7, "+": 8, "-": 8,
           "*": 9, "/": 9, "%": 9}
ASSIGNING = {"=", "+=", "-=", "*=", "/=", "%=", "&=", "|=", "^=", "<<=", ">>="}
RESERVED = {"let", "var", "if", "else", "while", "loop", "break", "continue", "return", "switch", "for", "lease", "call", "fn", "defer", "asm",
            "requires", "ensures", "cost", "cost_min", "invariant", "iterations", "region", "arena", "const", "struct", "record", "spawn"}
CLAUSES = ("requires", "ensures", "cost", "cost_min")
LOW, HIGH = -2 ** 63, 2 ** 63 - 1
FRAMES = 4096
FUEL = 300000
RUNS = 1500
SECONDS = 4

Lexeme = collections.namedtuple("Lexeme", "kind text line")
Outcome = collections.namedtuple("Outcome", "steps clause requires end least", defaults=(None,))


class Unsupported(Exception):
    pass


class Meaningless(Exception):
    pass


class Ended(Exception):
    pass


class Leave(Exception):
    def __init__(self, kind, label):
        Exception.__init__(self)
        self.kind = kind
        self.label = label


class Returned(Exception):
    def __init__(self, value):
        Exception.__init__(self)
        self.value = value


def lexemes(text):
    result, line, place = [], 1, 0
    text = text.rstrip()
    while place < len(text):
        found = LEXEME.match(text, place)
        if found is None:
            break
        line += text.count("\n", place, found.start(found.lastindex))
        result.append(Lexeme(("number", "word", "string", "sign")[found.lastindex - 1], found.group(found.lastindex), line))
        line += found.group(found.lastindex).count("\n")
        place = found.end()
    if result and result[-1].text == "#":
        result.pop()
    return result


class Routine:
    def __init__(self, name):
        self.name = name
        self.parameters = []
        self.requires = []
        self.cost = None
        self.least = None
        self.depth = None
        self.body = None
        self.fault = None


class Parser:
    def __init__(self, stream):
        self.stream = stream + [Lexeme("end", "", 0)]
        self.at = 0

    def peek(self):
        return self.stream[self.at].text

    def fresh_line(self):
        return self.at == 0 or self.stream[self.at].line != self.stream[self.at - 1].line

    def next(self):
        self.at += 1
        return self.stream[self.at - 1]

    def skip(self, text):
        if self.peek() == text and self.stream[self.at].kind != "end":
            self.at += 1
            return True
        return False

    def need(self, text):
        if not self.skip(text):
            raise Unsupported("line %d: %r where %r is needed" % (self.stream[self.at].line, self.peek(), text))

    def word(self):
        lexeme = self.next()
        if lexeme.kind != "word" or lexeme.text in RESERVED:
            raise Unsupported("line %d: the word %r" % (lexeme.line, lexeme.text))
        return lexeme.text

    def value(self, least=1):
        if self.peek() in ("-", "!") and self.stream[self.at].kind == "sign":
            left = (self.next().text + "one", self.value(10))
        else:
            left = self.atom()
        while self.stream[self.at].kind == "sign" and BINDING.get(self.peek(), 0) >= least:
            if self.fresh_line():
                raise Unsupported("line %d: a line that begins with an operator" % self.stream[self.at].line)
            sign = self.next().text
            left = ("two", sign, left, self.value(BINDING[sign] + 1))
        return left

    def atom(self):
        lexeme = self.next()
        if lexeme.kind == "number":
            return ("number", int(lexeme.text, 0))
        if lexeme.text == "(" and lexeme.kind == "sign":
            inner = self.value()
            self.need(")")
            return inner
        if lexeme.kind != "word" or lexeme.text in RESERVED or lexeme.text.startswith("'"):
            raise Unsupported("line %d: %r in an expression" % (lexeme.line, lexeme.text))
        if lexeme.text in ("true", "false"):
            return ("number", lexeme.text == "true")
        if self.peek() == "." and not self.fresh_line():
            self.next()
            name = lexeme.text + "." + self.word()
            return ("case", name, self.arguments() if self.peek() == "(" and not self.fresh_line() else [])
        if self.peek() == "(" and not self.fresh_line():
            return ("call", lexeme.text, self.arguments())
        if self.peek() == "[" and not self.fresh_line():
            self.next()
            inner = self.value()
            self.need("]")
            return ("read", lexeme.text, inner)
        return ("name", lexeme.text)

    def arguments(self):
        self.need("(")
        given = []
        while not self.skip(")"):
            given.append(self.value())
            if self.peek() != ")":
                self.need(",")
        return given

    def switched(self):
        selector = self.value()
        self.need("{")
        arms, other = [], []
        while not self.skip("}"):
            label = None if self.skip("else") else self.value()
            self.need("=>")
            if label is None:
                other = self.body()
            else:
                arms.append((label, self.body()))
        return ("switch", selector, arms, other)

    def body(self):
        self.need("{")
        result = []
        while not self.skip("}"):
            if self.skip(";"):
                continue
            result.append(self.statement())
            if not self.fresh_line() and self.peek() not in (";", "}"):
                raise Unsupported("line %d: %r after a statement" % (self.stream[self.at].line, self.peek()))
        return result

    def guard(self):
        if not self.fresh_line() and self.skip("if"):
            return self.value()
        return None

    def statement(self):
        label = None
        if self.peek().startswith("'"):
            label = self.next().text
            self.need(":")
        word = self.peek()
        if word in ("while", "loop"):
            return self.repeated(label)
        if label is not None:
            raise Unsupported("a label before " + word)
        if word == "{":
            return ("block", self.body())
        if word in ("let", "var"):
            self.next()
            name = self.word()
            if self.skip(":"):
                self.scalar()
            self.need("=")
            return ("define", name, self.value())
        if word == "if":
            self.next()
            condition, first, second = self.value(), self.body(), []
            if self.skip("else"):
                second = [self.statement()] if self.peek() == "if" else self.body()
            return ("if", condition, first, second)
        if word == "switch":
            self.next()
            return self.switched()
        if word in ("break", "continue"):
            self.next()
            target = self.next().text if not self.fresh_line() and self.peek().startswith("'") else None
            return ("leave", word, target, self.guard())
        if word == "return":
            self.next()
            return ("return", None if self.fresh_line() or self.peek() == "}" else self.value())
        target = self.atom()
        if self.peek() in ASSIGNING and not self.fresh_line() and target[0] in ("name", "read"):
            sign = self.next().text[:-1]
            return ("assign", target, sign, self.value())
        if target[0] != "call":
            raise Unsupported("line %d: a statement" % self.stream[self.at - 1].line)
        return ("run", target)

    def repeated(self, label):
        condition = self.value() if self.next().text == "while" else None
        bound = None
        while self.peek() != "{":
            word = self.next().text
            if word == "@":
                self.need("bound")
                self.need("(")
                bound = self.value()
                self.need(")")
            elif word == "iterations":
                self.word()
                self.need("<=")
                self.value(4)
            elif word == "invariant":
                self.value()
            else:
                raise Unsupported("%r in the head of a loop" % word)
        return ("repeat", label, condition, bound, self.body())

    def scalar(self):
        name = self.word()
        if name != "i64":
            raise Unsupported("the type " + name)


def renamed(value, names):
    if isinstance(value, list):
        return [renamed(inner, names) for inner in value]
    if not isinstance(value, tuple):
        return value
    if value and value[0] in ("name", "read", "call") and value[1] in names:
        value = (value[0], names[value[1]], *value[2:])
    return tuple(renamed(inner, names) for inner in value)


class Program:
    def __init__(self, text, folder=None):
        self.folder = folder
        self.stream = lexemes(text)
        self.routines = {}
        self.constants = {}
        self.regions = {}
        self.bytes = set()
        self.enums = {}
        self.unions = {}
        self.at = 0
        while self.at < len(self.stream):
            self.item()

    def item(self):
        word = self.stream[self.at].text
        line = self.stream[self.at].line
        if word in ("entry", "export", "spec"):
            self.at += 1
        elif word == "fn":
            self.routine()
        elif word in ("const", "region", "use", "arena"):
            stop = self.at
            while stop < len(self.stream) and self.stream[stop].line == line:
                stop += 1
            part = self.stream[self.at + 1:stop]
            # `arena NAME: len N` is the columnar declaration, which this interpreter does not read
            if not (word == "arena" and len(part) > 2 and part[2].text == "len"):
                getattr(self, "region" if word == "arena" else word)(part)
            self.at = stop
        else:
            start = self.at
            self.skip_line(line)
            if word == "enum":
                self.enum(self.stream[start + 1:self.at])

    def enum(self, part):
        text = " ".join(lexeme.text for lexeme in part)
        name, cases = text.split(" ", 1)
        cases = [case.strip() for case in re.findall(r"\w+(?: \([^)]*\))?", cases)]
        if "=" not in text:
            for number, case in enumerate(cases):
                self.enums[name + "." + case.split(" ")[0]] = (number, case.count("i64"))

    def skip_line(self, line):
        depth = 0
        while self.at < len(self.stream) and (depth > 0 or self.stream[self.at].line == line):
            depth += {"{": 1, "(": 1, "[": 1, "}": -1, ")": -1, "]": -1}.get(self.stream[self.at].text, 0)
            self.at += 1

    def const(self, part):
        try:
            self.constants[part[0].text] = Parser(part[2:]).value()
        except (Unsupported, IndexError):
            pass

    def use(self, part):
        words = [lexeme.text for lexeme in part if lexeme.text != "."]
        path = os.path.join(self.folder or "", *words) + ".rux"
        if self.folder is None or len(words) < 2 or not os.path.exists(path):
            return
        with open(path, encoding="latin-1") as handle:
            module = Program(handle.read(), self.folder)
        names = {name: words[-1] + "::" + name for name in (*module.routines, *module.constants, *module.regions) if "::" not in name}
        for routine in module.routines.values():
            routine.name = names.get(routine.name, routine.name)
            for field in ("requires", "cost", "least", "depth", "body"):
                setattr(routine, field, renamed(getattr(routine, field), names))
            self.routines[routine.name] = routine
        self.constants.update({names.get(name, name): renamed(value, names) for name, value in module.constants.items()})
        self.regions.update({names.get(name, name): sizes for name, sizes in module.regions.items()})
        self.bytes |= {names.get(name, name) for name in module.bytes}

    def region(self, part):
        words = [lexeme.text for lexeme in part]
        sizes = {word: int(words[place + 1]) for place, word in enumerate(words[:-1]) if word in ("len", "min", "max") and words[place + 1].isdigit()}
        if words[1:3] == [":", "["] and words[3] in ("i64", "u8") and words[4] == ";" and words[5].isdigit():
            sizes = {"len": int(words[5])}
            self.bytes.update(words[:1] * (words[3] == "u8"))
        elif any(case.startswith(words[2] + ".") for case in self.enums):
            self.unions[words[0]] = sorted(value for case, value in self.enums.items() if case.startswith(words[2] + "."))
        elif words[1:3] != [":", "i64"]:
            return
        self.regions[words[0]] = (sizes.get("len", sizes.get("min", 0)), sizes.get("len", sizes.get("max", 0)))

    def routine(self):
        start = self.at
        while self.at < len(self.stream) and self.stream[self.at].text != "{":
            self.at += 1
        depth = 0
        while self.at < len(self.stream):
            depth += {"{": 1, "}": -1}.get(self.stream[self.at].text, 0)
            self.at += 1
            if depth == 0:
                break
        parser = Parser(self.stream[start:self.at])
        parser.next()
        routine = Routine(parser.next().text)
        if routine.name in self.routines:
            raise Unsupported("two functions named " + routine.name)
        self.routines[routine.name] = routine
        routine.costed = any(lexeme.text in ("cost", "cost_min") for lexeme in self.stream[start:self.at])
        try:
            self.head(parser, routine)
            routine.body = parser.body()
        except Unsupported as fault:
            routine.fault = str(fault)

    def head(self, parser, routine):
        parser.need("(")
        while not parser.skip(")"):
            routine.parameters.append(parser.word())
            parser.need(":")
            parser.scalar()
            if parser.peek() != ")":
                parser.need(",")
        if parser.skip("->"):
            parser.scalar()
        while parser.peek() != "{":
            word = parser.next().text
            if word == "@":
                attribute = parser.word()
                parser.need("(")
                while attribute != "depth" and parser.peek() not in (")", ""):
                    parser.next()
                routine.depth = parser.value() if attribute == "depth" else routine.depth
                parser.need(")")
            elif word == "cost" and routine.cost is not None:
                raise Unsupported("two cost clauses")
            elif word == "cost":
                routine.cost = parser.value()
            elif word == "cost_min" and routine.least is not None:
                raise Unsupported("two cost_min clauses")
            elif word == "cost_min":
                routine.least = parser.value()
            elif word == "requires":
                routine.requires.append(parser.value())
            elif word == "ensures":
                parser.value()
            else:
                raise Unsupported("%r in the head of a function" % word)


def quotient(left, right):
    if right == 0:
        raise Ended("exit 72")
    result = abs(left) // abs(right)
    return result if (left < 0) == (right < 0) else -result


def ghost(name, given):
    if name == "imath::min":
        return min(given)
    if name == "imath::max":
        return max(given)
    if name == "imath::ilog2":
        if given[0] < 1:
            raise Meaningless(name)
        return given[0].bit_length() - 1
    if not 0 <= given[0] <= 5000:
        raise Meaningless(name)
    return 2 ** given[0]


class Machine:
    def __init__(self, program, contents, fuel=FUEL):
        self.program = program
        self.contents = {name: [(0,) if name in program.unions else 0] * sizes[0] for name, sizes in program.regions.items()}
        self.contents.update({name: list(values) for name, values in contents.items()})
        self.steps = 0
        self.fuel = fuel
        self.frames = collections.Counter()
        self.exact = False

    def step(self):
        self.steps += 1
        if self.steps >= self.fuel:
            raise Ended("the limit of steps of the interpreter")

    def kept(self, value):
        if not self.exact and not LOW <= value <= HIGH:
            raise Ended("a value outside i64")
        return value

    def compute(self, value, scopes):
        kind = value[0]
        if kind == "number":
            return value[1]
        if kind == "name":
            for scope in reversed(scopes):
                if value[1] in scope:
                    return scope[value[1]]
            if value[1] in self.program.constants:
                return self.compute(self.program.constants[value[1]], [])
            raise Unsupported("the name " + value[1])
        if kind == "two":
            return self.combined(value[1], self.compute(value[2], scopes), self.compute(value[3], scopes))
        if kind == "-one":
            return self.kept(-self.compute(value[1], scopes))
        if kind == "!one":
            return not self.compute(value[1], scopes)
        if kind == "case":
            if value[1] not in self.program.enums:
                raise Unsupported("the name " + value[1])
            return (self.program.enums[value[1]][0], *(self.compute(argument, scopes) for argument in value[2]))
        if kind == "read":
            return self.contents[value[1]][self.place(value, scopes)]
        return self.called(value[1], value[2], scopes)

    def place(self, target, scopes):
        index = self.compute(target[2], scopes)
        if target[1] not in self.contents:
            raise Unsupported("the region " + target[1])
        if not 0 <= index < len(self.contents[target[1]]):
            raise Ended("exit 71")
        return index

    def combined(self, sign, left, right):
        if sign == "&&":
            return left and right
        if sign == "||":
            return left or right
        if sign in ("<", "<=", ">", ">=", "==", "!="):
            return {"<": left < right, "<=": left <= right, ">": left > right, ">=": left >= right, "==": left == right, "!=": left != right}[sign]
        if sign in ("<<", ">>"):
            count = right & 63
            result = left << count if sign == "<<" else (left & (2 ** 64 - 1)) >> count
            return (result + 2 ** 63) % 2 ** 64 - 2 ** 63
        if sign in ("&", "|", "^"):
            return {"&": left & right, "|": left | right, "^": left ^ right}[sign]
        if sign == "/":
            return self.kept(quotient(left, right))
        if sign == "%":
            return left - right * quotient(left, right)
        return self.kept({"+": left + right, "-": left - right, "*": left * right}[sign])

    def called(self, name, given, scopes):
        if name == "len" and len(given) == 1 and given[0][0] == "name" and given[0][1] in self.contents:
            return len(self.contents[given[0][1]])
        values = [self.compute(argument, scopes) for argument in given]
        if name == "i64" and len(values) == 1:
            return int(values[0])
        if name == "u8" and len(values) == 1:
            if not 0 <= values[0] <= 255:
                raise Ended("a value outside u8")
            return int(values[0])
        routine = self.program.routines.get(name)
        if routine is None:
            if self.exact and name in ("imath::min", "imath::max", "imath::ilog2", "imath::pow2"):
                return ghost(name, values)
            raise Unsupported("a call to " + name)
        if not self.exact and not self.met(routine, values):
            raise Ended("exit 63")
        return self.enter(routine, values)

    def exactly(self, value, scope):
        steps, exact, fuel = self.steps, self.exact, self.fuel
        self.steps, self.exact, self.fuel = 0, True, FUEL
        try:
            return self.compute(value, [scope])
        finally:
            self.steps, self.exact, self.fuel = steps, exact, fuel

    def met(self, routine, values):
        if len(values) != len(routine.parameters):
            raise Unsupported("the number of arguments of " + routine.name)
        scope = dict(zip(routine.parameters, values))
        return all(self.exactly(clause, scope) for clause in routine.requires)

    def enter(self, routine, values):
        if routine.fault:
            raise Unsupported("%s: %s" % (routine.name, routine.fault))
        if routine.depth is not None and self.frames[routine.name] >= self.compute(routine.depth, []):
            raise Ended("exit 70")
        if sum(self.frames.values()) >= FRAMES:
            raise Ended("exit 78")
        self.frames[routine.name] += 1
        try:
            self.perform(routine.body, [dict(zip(routine.parameters, values))])
        except Returned as result:
            return result.value
        finally:
            self.frames[routine.name] -= 1
        return 0

    def perform(self, body, scopes):
        scopes = scopes + [{}]
        for statement in body:
            getattr(self, "do_" + statement[0])(scopes, *statement[1:])

    def do_block(self, scopes, body):
        self.perform(body, scopes)

    def do_define(self, scopes, name, value):
        self.step()
        scopes[-1][name] = self.compute(value, scopes)

    def do_assign(self, scopes, target, sign, value):
        self.step()
        if target[0] == "read":
            place = self.compute(target[2], scopes)
            value = self.compute(value, scopes)
            place = self.place(("read", target[1], ("number", place)), scopes)
            holder = self.contents[target[1]]
        else:
            place, value = target[1], self.compute(value, scopes)
            holder = next((scope for scope in reversed(scopes) if place in scope), None)
            if holder is None:
                raise Unsupported("the name " + place)
        holder[place] = self.combined(sign, holder[place], value) if sign else value

    def do_run(self, scopes, value):
        self.step()
        self.compute(value, scopes)

    def do_return(self, scopes, value):
        self.step()
        raise Returned(0 if value is None else self.compute(value, scopes))

    def do_if(self, scopes, condition, first, second):
        self.step()
        self.perform(first if self.compute(condition, scopes) else second, scopes)

    def do_switch(self, scopes, selector, arms, other):
        self.step()
        value = self.compute(selector, scopes)
        for label, body in arms:
            if not isinstance(value, tuple):
                if value == self.compute(label, scopes):
                    return self.perform(body, scopes)
            elif label[0] != "case" or label[1] not in self.program.enums:
                raise Unsupported("a label of a union")
            elif value[0] == self.program.enums[label[1]][0]:
                names = [name[1] for name in label[2]]
                return self.perform(body, scopes + [dict(zip(names, value[1:] + (0,) * len(names)))])
        self.perform(other, scopes)

    def do_leave(self, scopes, kind, label, condition):
        self.step()
        if condition is None or self.compute(condition, scopes):
            raise Leave(kind, label)

    def do_repeat(self, scopes, label, condition, bound, body):
        self.step()
        count, most = 0, None if bound is None else self.compute(bound, [])
        while condition is None or self.compute(condition, scopes):
            if most is not None and count >= most:
                raise Ended("exit 70")
            count += 1
            self.step()
            try:
                self.perform(body, scopes)
            except Leave as leave:
                if leave.label not in (None, label):
                    raise
                if leave.kind == "break":
                    return


def run(source, function, arguments, contents=None, fuel=FUEL):
    program = source if isinstance(source, Program) else Program(source)
    routine = program.routines[function]
    if routine.fault:
        raise Unsupported(routine.fault)
    machine = Machine(program, contents or {}, fuel)
    scope = dict(zip(routine.parameters, arguments))
    clause = least = None
    try:
        requires = machine.met(routine, arguments)
        if routine.cost is not None:
            clause = machine.exactly(routine.cost, scope)
        if routine.least is not None:
            least = machine.exactly(routine.least, scope)
    except Meaningless:
        requires = machine_requires(machine, routine, arguments)
    except Ended:
        return Outcome(0, None, False, "a clause that cannot be evaluated")
    if not requires:
        return Outcome(0, clause, False, "requires")
    try:
        end = machine.enter(routine, list(arguments))
    except Ended as reason:
        end = str(reason)
    except Leave:
        raise Unsupported("a jump out of a function")
    return Outcome(machine.steps, clause, True, end, least)


def machine_requires(machine, routine, arguments):
    try:
        return machine.met(routine, arguments)
    except Meaningless:
        return False


def literals(value):
    if isinstance(value, tuple) and len(value) == 2 and value[0] == "number":
        return {int(value[1])}
    if isinstance(value, (tuple, list)):
        return set().union(*(literals(inner) for inner in value))
    return set()


def candidates(program, routine, chance):
    found = literals([routine.requires, routine.cost, routine.least, routine.body]) | {0, 1, 2}
    close = sorted({sign * value + step for value in found if value <= 10 ** 7 for sign in (1, -1) for step in (-1, 0, 1)} | set(range(-3, 13)))
    if not routine.parameters:
        yield from itertools.repeat((), 20)
        return
    if len(close) ** len(routine.parameters) <= RUNS:
        yield from itertools.product(close, repeat=len(routine.parameters))
    while True:
        top = chance.choice([12, 40, 200, max(close)])
        yield tuple(chance.choice(close) if chance.random() < 0.3 else chance.randint(-3, max(3, top)) for name in routine.parameters)


def filled(program, chance):
    result = {}
    for name, (least, most) in program.regions.items():
        size = chance.choice([least, most, chance.randint(least, max(least, most))])
        way = chance.randrange(5)
        values = [chance.randint(-5, 60) for index in range(size)] if way < 3 else [(-(2 ** 40), 2 ** 40)[way - 3]] * size
        if name in program.unions:
            cases = [chance.choice(program.unions[name]) for index in range(size)]
            values = [(number, *(chance.randint(-60, 60) for payload in range(count))) for number, count in cases]
        if name in program.bytes:
            values = [value % 256 for value in values]
        result[name] = sorted(values) if way == 1 else values
    return result


def tried(program, routine, chance, lower):
    slacks, unclear, start = [], None, time.time()
    worst = None
    for count, arguments in enumerate(candidates(program, routine, chance)):
        if len(slacks) >= RUNS or count >= 40 * RUNS or time.time() - start > SECONDS:
            break
        got = run(program, routine.name, arguments, filled(program, chance))
        if not got.requires or lower and isinstance(got.end, str):
            continue
        clause = got.least if lower else got.clause
        if clause is None:
            unclear = arguments
            continue
        slacks.append(got.steps - clause if lower else clause - got.steps)
        if slacks[-1] == min(slacks):
            worst = arguments, got.steps, clause, got.end
    return slacks, worst, unclear


def judged(program, routine, place, tight, lower):
    try:
        if routine.fault:
            raise Unsupported(routine.fault)
        slacks, worst, unclear = tried(program, routine, random.Random(routine.name), lower)
    except (Unsupported, RecursionError) as fault:
        print(place + "not run: %s" % fault)
        return False
    notes = ["the clause has no meaning at %s" % (unclear,)] if unclear is not None else []
    if not slacks:
        print(place + ", ".join(["not run: no arguments meet the requires"] + notes))
        return False
    if tight:
        notes.append("the clause is reached" if 0 in slacks else "the clause is not reached")
    what = "steps minus cost_min" if lower else "clause minus steps"
    line = "%sruns=%d %s: largest=%d smallest=%d" % (place, len(slacks), what, max(slacks), min(slacks))
    if min(slacks) < 0:
        notes.append("FAIL %d steps and the clause is %d at %s, end: %s" % (*worst[1:3], worst[0], worst[3]))
    print(", ".join([line] + notes))
    return min(slacks) < 0


def report(path, tight):
    failed = False
    with open(path, encoding="latin-1") as handle:
        text = handle.read()
    try:
        program = Program(text, os.path.dirname(os.path.abspath(path)))
    except Unsupported as fault:
        print("%s: not run: %s" % (path, fault))
        return False
    for routine in program.routines.values():
        if not routine.costed:
            continue
        place = "%s: %s: " % (path, routine.name)
        for lower in (False, True):
            if (routine.least if lower else routine.cost) is not None or routine.fault and not lower:
                failed |= judged(program, routine, place, tight, lower)
    return failed


def main():
    paths = [word for word in sys.argv[1:] if word != "--tight"]
    if not paths or any(path.startswith("-") for path in paths):
        sys.stderr.write("usage: interpret.py [--tight] FILE.rux ...\n")
        return 2
    sys.setrecursionlimit(100000)
    results = [report(path, "--tight" in sys.argv[1:]) for path in paths]
    return 1 if any(results) else 0


if __name__ == "__main__":
    sys.exit(main())
