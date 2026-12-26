import re
import sys
from math import gcd

NUMBER_LIMIT = 2 ** 24
SIZE_LIMIT = 4194304
TERM_LIMIT = 15
HYP_LIMIT = 64
OBLIGATION_LIMIT = 4096
CERTIFICATE_LIMIT = 270336
DECLARATION_LIMIT = {"spec": 8, "app": 256, "mono": 64, "cell": 64, "store": 32, "rapp": 32}
ELEMENT_LIMIT = 16

TAGS = ("req", "inv", "guard", "ssa", "cell", "ens")
LISTED_TAGS = ("req", "inv", "ens")
EXIT = {"accepted": 0, "refused": 11, "malformed": 12, "limit": 13, "unsupported": 14}

NAT = re.compile(r"(?:0|[1-9][0-9]*)\Z")
INT = re.compile(r"(?:0|-?[1-9][0-9]*)\Z")
NAME = re.compile(r"[A-Za-z_$#][A-Za-z0-9_$#]*\Z")


class Stop(Exception):
    def __init__(self, verdict, condition):
        Exception.__init__(self, condition)
        self.verdict = verdict
        self.condition = condition


class Refused(Exception):
    pass


def form(condition, name):
    if not condition:
        raise Stop("malformed", name)


def limit(condition, name):
    if not condition:
        raise Stop("limit", name)


def need(condition, name):
    if not condition:
        raise Refused(name)


def lin(terms, constant=0):
    return (tuple(sorted((name, factor) for name, factor in terms.items() if factor)), constant)


ZERO = lin({})


def number(value):
    return ((), value)


def variable(name):
    return (((name, 1),), 0)


def add(left, right, scale=1):
    terms = dict(left[0])
    for name, factor in right[0]:
        terms[name] = terms.get(name, 0) + scale * factor
    return lin(terms, left[1] + scale * right[1])


def negated(value):
    return add(number(-1), value, -1)


def factor_of(value, name):
    return dict(value[0]).get(name, 0)


def names_of(value):
    return [name for name, factor in value[0]]


def show(value):
    words = ["%d*%s" % (factor, name) for name, factor in value[0]]
    if value[1] or not words:
        words.append(str(value[1]))
    return " ".join(words)


class Obligation:
    def __init__(self, index):
        self.index = index
        self.text = []
        self.hyps = []
        self.goal = None
        self.pair = None
        self.rule = None
        self.arguments = ()
        self.certificate = []
        self.line = 0
        self.accepted = False
        self.reason = None

    def facts(self):
        return {value for tag, value in self.hyps}


class File:
    def __init__(self):
        self.specs = []
        self.sources = []
        self.apps = {}
        self.monos = {}
        self.cells = {}
        self.rapps = {}
        self.stores = {}
        self.obligations = []
        self.certificate_count = 0


class Reader:
    def __init__(self, data):
        self.file = File()
        self.lines = data.decode("latin-1").split("\n")
        self.position = 0
        self.forms = {}

    def nat(self, word):
        form(NAT.match(word), "number.nat")
        return self.bounded(word)

    def int(self, word):
        form(INT.match(word), "number.int")
        return self.bounded(word)

    def bounded(self, word):
        limit(len(word) <= 9 and abs(int(word)) <= NUMBER_LIMIT, "number.limit")
        return int(word)

    def name(self, word):
        form(NAME.match(word), "name.shape")
        return word

    def lin(self, words):
        text = " ".join(words)
        value = self.forms.get(text)
        if value is None:
            value = self.forms[text] = self.new_lin(words)
        return value

    def new_lin(self, words):
        form(words, "lin.empty")
        if words == ["0"]:
            return ZERO
        terms = []
        constant = 0
        for index, word in enumerate(words):
            if "*" not in word:
                form(index == len(words) - 1, "lin.constant-last")
                constant = self.int(word)
                form(constant != 0, "lin.constant-zero")
                break
            left, right = word.split("*", 1)
            factor = self.int(left)
            form(factor != 0, "lin.factor-zero")
            name = self.name(right)
            if terms:
                form(terms[-1][0] <= name, "lin.order")
                form(terms[-1][0] != name, "lin.repeated")
            limit(len(terms) < TERM_LIMIT, "lin.terms")
            terms.append((name, factor))
        total = {}
        for name, factor in terms:
            total[name] = total.get(name, 0) + factor
        return lin(total, constant)

    def read(self):
        if self.lines == [""]:
            return self.file
        form(self.lines[-1] == "", "file.last-newline")
        self.lines.pop()
        while self.position < len(self.lines):
            line = self.lines[self.position]
            words = line.split(" ")
            kind = words[0]
            if kind == "obligation":
                self.sources_complete()
                self.obligation(words)
                continue
            reader = getattr(self, "read_" + kind, None) if kind in DECLARATIONS else None
            form(reader is not None, "line.kind")
            form(not self.file.obligations, "order.declaration-first")
            if kind in DECLARATION_LIMIT:
                present = {"spec": self.file.specs, "app": self.file.apps, "mono": self.file.monos, "cell": self.file.cells,
                           "store": self.file.stores, "rapp": self.file.rapps}[kind]
                limit(len(present) < DECLARATION_LIMIT[kind], "count." + kind)
            if kind not in ("spec", "src"):
                self.sources_complete()
            reader(words[1:])
            self.position += 1
        self.position -= 1
        self.sources_complete()
        self.declared_together()
        return self.file

    def sources_complete(self):
        form(len(self.file.sources) == len(self.file.specs), "src.missing")

    def equation(self, words):
        form(len(words) == 6, "spec.words")
        return (self.name(words[0]), *(self.int(word) for word in words[1:]))

    def read_spec(self, words):
        value = self.equation(words)
        form(not self.file.sources, "spec.before-src")
        form(not self.file.apps, "spec.before-app")
        form(value[0] not in [spec[0] for spec in self.file.specs], "spec.once")
        self.file.specs.append(value)

    def read_src(self, words):
        value = self.equation(words)
        form(len(self.file.sources) < len(self.file.specs), "src.without-spec")
        if len(self.file.sources) < len(self.file.specs):
            form(value == self.file.specs[len(self.file.sources)], "src.equal")
        self.file.sources.append(value)

    def read_app(self, words):
        form(len(words) >= 3, "app.words")
        name = self.name(words[0])
        function = self.name(words[1])
        argument = self.lin(words[2:])
        form(function in [spec[0] for spec in self.file.specs], "app.function")
        form(name not in self.file.apps, "app.once")
        self.file.apps[name] = (function, argument)

    def read_mono(self, words):
        form(len(words) == 3, "mono.words")
        name, left, right = (self.name(word) for word in words)
        form(name == "mono$%d$%s$%s" % (len(left), left, right), "mono.name")
        form(name not in self.file.monos, "mono.once")
        self.file.monos[name] = (left, right)

    def read_cell(self, words):
        form(len(words) >= 4, "cell.words")
        name = self.name(words[0])
        region = self.name(words[1])
        version = self.nat(words[2])
        index = self.lin(words[3:])
        form(not self.file.stores, "cell.before-store")
        form(name not in self.file.cells, "cell.once")
        self.file.cells[name] = (region, version, index)

    def read_rapp(self, words):
        form(len(words) == 4, "rapp.words")
        name = self.name(words[0])
        region = self.name(words[1])
        version = self.nat(words[2])
        count = self.nat(words[3])
        form(count <= ELEMENT_LIMIT, "rapp.elements")
        form(name not in self.file.rapps, "rapp.once")
        self.file.rapps[name] = (region, version, count)

    def read_store(self, words):
        form(len(words) >= 5, "store.words")
        region = self.name(words[0])
        before = self.nat(words[1])
        after = self.nat(words[2])
        index = variable(words[3]) if NAME.match(words[3]) else number(self.nat(words[3]))
        value = self.lin(words[4:])
        form(after == before + 1, "store.version")
        form((region, before) not in self.file.stores, "store.once")
        self.file.stores[region, before] = (index, value)

    def declared_together(self):
        file = self.file
        seen = set()
        for group in (file.apps, file.monos, file.rapps, file.cells):
            for name in group:
                form(name not in seen, "declared.once")
                seen.add(name)
        finished = set()
        open_nodes = set()

        def visit(node):
            if node in finished:
                return
            form(node not in open_nodes, "declared.circle")
            if node in open_nodes:
                return
            open_nodes.add(node)
            for other in depends_directly(file, node):
                visit(other)
            open_nodes.discard(node)
            finished.add(node)

        for name in seen:
            visit(name)
        for region, before in file.stores:
            visit((region, before + 1))

    def next_text(self, word):
        self.position += 1
        form(self.position < len(self.lines), "obligation.complete")
        line = self.lines[self.position]
        form(line.startswith(word + " "), "obligation." + word)
        return line[len(word) + 1:]

    def obligation(self, words):
        file = self.file
        limit(len(file.obligations) < OBLIGATION_LIMIT, "count.obligations")
        form(len(words) == 2, "obligation.words")
        form(self.nat(words[1]) == len(file.obligations) + 1, "obligation.number")
        item = Obligation(len(file.obligations) + 1)
        item.text = [self.next_text(word) for word in ("at", "what", "note", "help")]
        while self.following("hyp "):
            limit(len(item.hyps) < HYP_LIMIT, "count.hyps")
            hyp = self.next_text("hyp").split(" ")
            form(hyp[0] in TAGS, "hyp.tag")
            item.hyps.append((hyp[0], self.lin(hyp[1:])))
        item.goal = self.lin(self.next_text("goal").split(" "))
        if self.following("pair "):
            item.pair = self.lin(self.next_text("pair").split(" "))
        rule = self.next_text("rule").split(" ")
        item.line = self.position + 1
        item.rule = rule[0]
        form(rule[0] in RULES, "rule.known")
        item.arguments = getattr(self, "rule_" + rule[0])(rule[1:], item)
        form(item.pair is None or item.rule == "R3", "pair.only-r3")
        limit(file.certificate_count + len(item.certificate) <= CERTIFICATE_LIMIT, "count.certificate")
        file.certificate_count += len(item.certificate)
        file.obligations.append(item)
        self.position += 1

    def following(self, word):
        return self.position + 1 < len(self.lines) and self.lines[self.position + 1].startswith(word)

    def rule_R1(self, words, item):
        item.certificate = [self.nat(word) for word in words]
        return ()

    def rule_R2(self, words, item):
        form(len(words) == 4, "R2.words")
        return self.nat(words[0]), self.nat(words[1]), self.int(words[2]), self.nat(words[3])

    rule_R12 = rule_R2

    def rule_R3(self, words, item):
        form(len(words) == (3 if item.pair is None else 5), "R3.words")
        return (self.name(words[0]), *(self.nat(word) for word in words[1:]))

    def rule_R4(self, words, item):
        form(len(words) >= 3, "R4.words")
        return self.name(words[0]), self.lin(words[1:-1]), self.nat(words[-1])

    def rule_R5(self, words, item):
        form(len(words) >= 3, "R5.words")
        return self.lin(words[:-2]), self.nat(words[-2]), self.nat(words[-1])

    def rule_R9(self, words, item):
        count = 0
        while count < len(words) and NAME.match(words[count]):
            count += 1
        form(1 <= count <= 3, "R9.names")
        names = tuple(words[:count])
        rest = words[count:]
        if count == 2:
            form(len(rest) >= 2, "R9.words")
            names += (self.int(rest[0]), self.int(rest[1]))
            rest = rest[2:]
        item.certificate = [self.nat(word) for word in rest]
        return names

    def rule_R11(self, words, item):
        form(len(words) >= 3, "R11.words")
        return self.name(words[0]), self.nat(words[1]), self.lin(words[2:])

    def rule_R13(self, words, item):
        form(len(words) >= 2, "R13.words")
        return self.int(words[0]), self.lin(words[1:])

    def rule_R14(self, words, item):
        form(len(words) == 4, "R14.words")
        case, direction = self.nat(words[0]), self.nat(words[1])
        form(case <= 2, "R14.case")
        form(direction <= 1, "R14.direction")
        old, new = self.name(words[2]), self.name(words[3])
        form(old in self.file.cells and new in self.file.cells, "R14.cells")
        return case, direction, old, new

    def rule_R15(self, words, item):
        form(len(words) == 2, "R15.words")
        direction = self.nat(words[0])
        form(direction <= 1, "R15.direction")
        name = self.name(words[1])
        form(name in self.file.rapps, "R15.rapp")
        return direction, name

    def rule_R16(self, words, item):
        form(len(words) >= 2, "R16.words")
        item.certificate = [self.nat(word) for word in words[2:]]
        return self.int(words[0]), self.int(words[1])


DECLARATIONS = ("spec", "src", "app", "mono", "rapp", "cell", "store")
RULES = ("R1", "R2", "R3", "R4", "R5", "R9", "R11", "R12", "R13", "R14", "R15", "R16")


def depends_directly(file, node):
    if isinstance(node, tuple):
        region, version = node
        if (region, version - 1) not in file.stores:
            return []
        index, value = file.stores[region, version - 1]
        return names_of(index) + names_of(value) + [(region, version - 1)]
    if node in file.apps:
        return names_of(file.apps[node][1])
    if node in file.monos:
        return list(file.monos[node])
    if node in file.cells:
        region, version, index = file.cells[node]
        return names_of(index) + [(region, version)]
    if node in file.rapps:
        return [file.rapps[node][:2]]
    return []


def tightened(value):
    divisor = gcd(*(factor for name, factor in value[0])) or 1
    return tuple((name, factor // divisor) for name, factor in value[0]), value[1] // divisor


def contradiction(certificate, atoms):
    total = {}
    constant = 0
    for scale, value in zip(certificate, atoms):
        if scale:
            for name, factor in value[0]:
                total[name] = total.get(name, 0) + scale * factor
            constant += scale * value[1]
    need(not any(total.values()), "sum.names-cancel")
    need(constant < 0, "sum.negative")


class Judge:
    def __init__(self, file):
        self.file = file

    def run(self):
        for item in self.file.obligations:
            try:
                getattr(self, "judge_" + item.rule)(item, *item.arguments)
                self.cells_supported(item)
                item.accepted = True
            except Refused as fault:
                item.reason = str(fault)
        return all(item.accepted for item in self.file.obligations)

    def cells_supported(self, item):
        for tag, value in item.hyps:
            if tag == "cell":
                need(any(self.supports(other, value) for other in self.file.obligations[:item.index - 1]), "cell.supported")

    def supports(self, other, value):
        return other.accepted and other.rule in ("R14", "R15") and other.goal == value

    def judge_R1(self, item):
        need(len(item.certificate) == len(item.hyps) + 1, "R1.count")
        atoms = [tightened(value) for tag, value in item.hyps]
        contradiction(item.certificate, atoms + [tightened(negated(item.goal))])


def printed(file):
    lines = []
    for word, group in (("spec", file.specs), ("src", file.sources)):
        lines += ["%s %s %d %d %d %d %d" % (word, *value) for value in group]
    lines += ["app %s %s %s" % (name, value[0], show(value[1])) for name, value in file.apps.items()]
    lines += ["mono %s %s %s" % (name, *value) for name, value in file.monos.items()]
    lines += ["rapp %s %s %d %d" % (name, *value) for name, value in file.rapps.items()]
    lines += ["cell %s %s %d %s" % (name, value[0], value[1], show(value[2])) for name, value in file.cells.items()]
    for (region, before), (index, value) in file.stores.items():
        place = names_of(index)[0] if index[0] else str(index[1])
        lines.append("store %s %d %d %s %s" % (region, before, before + 1, place, show(value)))
    for item in file.obligations:
        lines.append("obligation %d" % item.index)
        lines += [word + " " + text for word, text in zip(("at", "what", "note", "help"), item.text)]
        lines += ["hyp %s %s" % (tag, show(value)) for tag, value in item.hyps]
        lines.append("goal " + show(item.goal))
        if item.pair is not None:
            lines.append("pair " + show(item.pair))
        words = [show(word) if isinstance(word, tuple) else str(word) for word in item.arguments]
        lines.append(" ".join(["rule", item.rule] + words + [str(value) for value in item.certificate]))
    return "".join(line + "\n" for line in lines)


def assumed(file):
    seen = {}
    for item in file.obligations:
        for tag, value in item.hyps:
            if tag in LISTED_TAGS:
                seen.setdefault((tag, value))
    return "".join("assume %s %s\n" % (tag, show(value)) for tag, value in seen)


def explained(file):
    blocks = []
    for item in file.obligations:
        if not item.accepted:
            place, what, note, help_text = item.text
            blocks.append("error: %s\n  --> %s\n   | %s\n   = help: %s\n" % (what, place, note, help_text))
    return "".join(blocks)


def check(data, only_print=False):
    reader = None
    try:
        limit(len(data) <= SIZE_LIMIT, "file.size")
        reader = Reader(data)
        file = reader.read()
        if only_print:
            return "accepted", printed(file), "", file
        if any(not hasattr(Judge, "judge_" + item.rule) for item in file.obligations):
            return "unsupported", "", "check: a rule is not supported\n", file
        if Judge(file).run():
            return "accepted", assumed(file) + "proved %d\n" % len(file.obligations), "", file
        return "refused", "", explained(file), file
    except Stop as stop:
        line = reader.position + 1 if reader else 0
        return stop.verdict, "", "check: line %d: %s: %s\n" % (line, stop.verdict, stop.condition), None


def main():
    if sys.argv[1:] not in ([], ["--print"]):
        sys.stderr.write("usage: check.py [--print] < FILE\n")
        return 15
    verdict, out, err, file = check(sys.stdin.buffer.read(SIZE_LIMIT + 1), sys.argv[1:] == ["--print"])
    sys.stdout.buffer.write(out.encode("latin-1"))
    sys.stdout.buffer.flush()
    sys.stderr.buffer.write(err.encode("latin-1"))
    return EXIT[verdict]


if __name__ == "__main__":
    sys.exit(main())
