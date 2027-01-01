import re
import sys
from math import gcd

NUMBER_LIMIT = 2 ** 24
SIZE_LIMIT = 4194304
TERM_LIMIT = 15
HYP_LIMIT = 64
OBLIGATION_LIMIT = 16384
CERTIFICATE_LIMIT = 1081344
DECLARATION_LIMIT = {"spec": 8, "app": 256, "mono": 64, "cell": 256, "store": 128, "rapp": 128, "ilog2": 64, "min": 64}
ELEMENT_LIMIT = 16
SCALE_LIMIT = 2 ** 28
ARGUMENT_LIMIT = 1024
ENTRY_LIMIT = 1024
DEPTH_LIMIT = 4096
BLOCK_LIMIT, PART_LIMIT, PLACE_LIMIT = 1024, 8192, 32768
ATOM_LIMIT, PRODUCT_LIMIT = 8, 64

TAGS = ("req", "inv", "guard", "ssa", "cell", "ens", "law")
LISTED_TAGS = ("req", "inv", "ens")
EXIT = {"accepted": 0, "refused": 11, "malformed": 12, "limit": 13, "unsupported": 14}
LAWS = {"min_eq_left": ("min", True), "min_eq_right": ("min", True), "ilog2_nonneg": ("ilog2", False),
        "pow2_ilog2_le": ("ilog2", False), "lt_pow2_ilog2": ("ilog2", False)}
POWER_LAWS = ("pow2_ilog2_le", "lt_pow2_ilog2")
POWER_OF_TWO = (2, 0, 0, 1, 2)

NAT = re.compile(r"(?:0|[1-9][0-9]*)\Z")
INT = re.compile(r"(?:0|-?[1-9][0-9]*)\Z")
NAME = re.compile(r"[A-Za-z_$#][A-Za-z0-9_$#]*\Z")


class Stop(Exception):
    def __init__(self, verdict, condition):
        Exception.__init__(self, condition)
        self.verdict = verdict
        self.condition = condition
        self.line = None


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


def without(value, name):
    return tuple((other, factor) for other, factor in value[0] if other != name), value[1]


def replaced(value, name, new):
    return add(without(value, name), new, factor_of(value, name))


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
        self.goal = self.pair = self.rule = self.reason = None
        self.text, self.hyps, self.arguments, self.certificate = [], [], (), []
        self.line = 0
        self.accepted = False

    def facts(self):
        return {value for tag, value in self.hyps}

    def facts_without_laws(self):
        return {value for tag, value in self.hyps if tag != "law"}


class Block:
    def __init__(self, *head):
        (self.least, self.name, self.depth, self.parameters, self.clause), self.parts, self.counters = head, [], set()

    def head(self):
        start = ["min", self.name] if self.least else [self.name, str(self.depth)]
        return " ".join([*start, *self.parameters, "|", show(self.clause)])


class File:
    def __init__(self):
        self.specs, self.sources, self.obligations, self.blocks = [], [], [], []
        self.apps, self.ghosts, self.monos, self.cells, self.rapps, self.stores = {}, {}, {}, {}, {}, {}
        self.certificate_count = self.place_count = 0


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
            words = self.lines[self.position].split(" ")
            kind = words[0]
            if kind == "cost":
                self.block(words[1:])
                continue
            form(not self.file.blocks, "order.block-last")
            if kind == "obligation":
                self.sources_complete()
                self.obligation(words)
                continue
            reader = getattr(self, "read_" + kind, None) if kind in DECLARATIONS else None
            form(reader is not None, "line.kind")
            form(not self.file.obligations, "order.declaration-first")
            if kind in DECLARATION_LIMIT:
                present = getattr(self.file, "ghosts" if kind in ("ilog2", "min") else kind + "s")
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

    def read_ilog2(self, words, kind="ilog2"):
        name = self.name("".join(words[:1]))
        groups = " ".join(words[1:]).split(" | ")
        form(len(groups) == (2 if kind == "min" else 1), "ghost.forms")
        form(name not in self.file.ghosts, "ghost.once")
        self.file.ghosts[name] = (kind, tuple(self.lin(group.split(" ")) for group in groups))

    def read_min(self, words):
        self.read_ilog2(words, "min")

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
        for group in (file.apps, file.ghosts, file.monos, file.rapps, file.cells):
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

    def block(self, words):
        file = self.file
        limit(len(file.blocks) < BLOCK_LIMIT, "count.blocks")
        least = words[:1] == ["min"] and any(map(NAME.match, words[1:2]))
        if least:
            words[:2] = words[1], "0"
        groups = [group.split(" ") for group in " ".join(words).split(" | ")]
        form(len(groups) == 2 and len(groups[0]) >= 2, "cost.words")
        name, depth, *parameters = groups[0]
        block = Block(least, self.name(name), self.nat(depth), [self.name(word) for word in parameters], self.lin(groups[1]))
        form(block.depth <= DEPTH_LIMIT, "cost.depth")
        form(len(set(parameters)) == len(parameters), "cost.parameter-once")
        form(not any(declared(file, word) for word in parameters), "cost.parameter-declared")
        file.blocks.append(block)
        file.place_count += len(parameters)
        limit(file.place_count <= PLACE_LIMIT, "count.parameters")
        while self.following("part "):
            groups = [group.split(" ") for group in self.next_text("part").split(" | ")]
            limit(len(block.parts) < PART_LIMIT, "count.parts")
            number, kind, *words = groups[0] + [""] * (len(groups[0]) < 2)
            form(kind in SHAPES, "part.kind")
            form(not least or kind not in ("loop", "self"), "part.upper-only")
            form(self.nat(number) == len(block.parts) + 1, "part.number")
            form(len(words) == len(SHAPES[kind]), "part.words")
            form(len(groups) - 1 == (kind in ("alt", "iter")) or kind == "call" and len(groups) >= 2, "part.forms")
            file.place_count += len(groups) - 1 if kind == "call" else 1
            limit(file.place_count <= PLACE_LIMIT, "count.places")
            words = [getattr(self, place)(word) for place, word in zip(SHAPES[kind], words)]
            form(kind not in ("seq", "alt") or words[0] != words[1], "part.different")
            block.parts.append((kind, *words, *(self.lin(group) for group in groups[1:])))
        words = self.next_text("total").split(" ")
        form(len(words) == 2, "total.words")
        block.total = self.word_part(words[0]), self.word_shown(words[1])
        self.position += 1

    def word_part(self, word):
        form(1 <= self.nat(word) <= len(self.file.blocks[-1].parts), "part.reference")
        return self.nat(word)

    def word_shown(self, word):
        form(1 <= self.nat(word) <= len(self.file.obligations), "part.obligation")
        return self.nat(word)

    def word_variable(self, word):
        form(word not in self.file.blocks[-1].parameters, "iter.parameter")
        form(not declared(self.file, word), "iter.declared")
        form(word not in self.file.blocks[-1].counters, "iter.once")
        self.file.blocks[-1].counters.add(word)
        return self.name(word)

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

    def rule_R17(self, words, item):
        form(words and words[0] in LAWS, "R17.law")
        law = words[0]
        kind, directed = LAWS[law]
        form(len(words) == 2 + directed + (law in POWER_LAWS), "R17.words")
        directions = [self.nat(word) for word in words[1:1 + directed]]
        form(max(directions, default=0) <= 1, "R17.direction")
        names = [self.name(word) for word in words[1 + directed:]]
        form(self.file.ghosts.get(names[0], ("",))[0] == kind, "R17." + kind)
        if law in POWER_LAWS:
            form(names[1] in self.file.apps, "R17.app")
        return (law, *directions, *names)


DECLARATIONS = ("spec", "src", "app", "ilog2", "min", "mono", "rapp", "cell", "store")
RULES = ("R1", "R2", "R3", "R4", "R5", "R9", "R11", "R12", "R13", "R14", "R15", "R16", "R17")

SHAPES = {"zero": (), "one": (), "self": (), "seq": ("word_part", "word_part"), "alt": ("word_part", "word_part", "word_shown", "word_shown"),
          "loop": ("word_part", "nat"), "iter": ("word_part", "word_variable", "word_shown", "word_shown"),
          "call": ("name", "word_shown", "word_shown")}


def declared(file, name):
    return name in file.apps or name in file.ghosts or name in file.monos or name in file.cells or name in file.rapps


def depends_directly(file, node):
    if isinstance(node, tuple):
        region, version = node
        if (region, version - 1) not in file.stores:
            return []
        index, value = file.stores[region, version - 1]
        return names_of(index) + names_of(value) + [(region, version - 1)]
    if node in file.apps:
        return names_of(file.apps[node][1])
    if node in file.ghosts:
        return [name for value in file.ghosts[node][1] for name in names_of(value)]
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
        self.products = {}
        for name, pair in file.monos.items():
            self.products.setdefault(frozenset(pair), name)
        self.applications = {}
        for name, value in file.apps.items():
            self.applications.setdefault(value, name)
        self.reads = {}
        for name, value in file.cells.items():
            self.reads.setdefault(value, name)
        self.specs = {spec[0]: spec[1:] for spec in file.specs}
        self.dependence = {}
        self.cell_goals = {}
        self.law_goals = {}

    def run(self):
        for item in self.file.obligations:
            try:
                getattr(self, "judge_" + item.rule)(item, *item.arguments)
                self.cells_supported(item)
                self.laws_supported(item)
                item.accepted = True
                self.law_goals.setdefault(item.goal, []).append(item)
                if item.rule in ("R14", "R15"):
                    self.cell_goals.setdefault(item.goal, []).append(item)
            except Refused as fault:
                item.reason = str(fault)
            except Stop as stop:
                stop.line = item.line
                raise
        return all(item.accepted for item in self.file.obligations)

    def cells_supported(self, item):
        facts = item.facts()
        for tag, value in item.hyps:
            if tag == "cell":
                need(any(self.supports(other, facts) for other in self.cell_goals.get(value, ())), "cell.supported")

    def supports(self, other, facts):
        try:
            if other.rule == "R14":
                need(all(fact in facts for fact in self.case_facts(other)), "cell.case-fact")
            return True
        except Refused:
            return False

    def laws_supported(self, item):
        facts = item.facts()
        cells, laws = ({value for tag, value in item.hyps if tag == kind} for kind in ("cell", "law"))
        usable = {value for tag, value in item.hyps if tag not in ("cell", "law")}
        for tag, value in item.hyps:
            if tag == "law":
                need(any(self.shows(other, facts, usable, cells, laws) for other in self.law_goals.get(value, ())), "law.supported")
                usable.add(value)

    def shows(self, other, facts, usable, cells, laws):
        try:
            need(other.rule != "R3", "law.not-r3")
            need(other.rule != "R4", "law.not-r4")
            for fact in other.facts() - usable:
                need(fact in facts, "law.hyp")
                need(fact not in cells, "law.not-cell")
                need(fact not in laws, "law.before")
            return True
        except Refused:
            return False

    def case_facts(self, item):
        case, direction, old, new = item.arguments
        region, before, place = self.file.cells[old]
        index = self.file.stores[region, before][0]
        if not index[0]:
            return []
        if case == 0:
            return [add(add(index, place, -1), number(-1))]
        if case == 1:
            return [add(add(place, index, -1), number(-1))]
        return [add(place, index, -1), add(index, place, -1)]

    def earlier(self, item, index, kinds=None):
        need(1 <= index < item.index, "body.earlier")
        body = self.file.obligations[index - 1]
        need(body.accepted, "body.accepted")
        if kinds is None:
            need(body.rule != "R3", "body.not-r3")
            need(body.rule != "R4", "body.not-r4")
        else:
            need(body.rule in kinds, "body.for-all")
        return body

    def depends(self, node, name):
        if node == name:
            return True
        key = node, name
        if key not in self.dependence:
            self.dependence[key] = any(self.depends(other, name) for other in depends_directly(self.file, node))
        return self.dependence[key]

    def lin_depends(self, value, name):
        return any(self.depends(other, name) for other in names_of(value))

    def product(self, left, right, scale):
        total = {}

        def put(name, factor):
            total[name] = total.get(name, 0) + factor

        for factor in [factor for name, factor in left[0]] + [left[1]]:
            need(abs(scale * factor) <= SCALE_LIMIT, "product.scale")
        for name, factor in left[0]:
            for other, other_factor in right[0]:
                together = self.products.get(frozenset((name, other)))
                need(together is not None, "product.declared")
                if together is not None:
                    put(together, factor * other_factor)
            put(name, factor * right[1])
        for other, other_factor in right[0]:
            put(other, left[1] * other_factor)
        return lin(total, left[1] * right[1])

    def equality(self, item, first, second):
        self.hyp_number(item, first, "equality.first")
        self.hyp_number(item, second, "equality.second")
        value = item.hyps[first - 1][1]
        need(add(value, item.hyps[second - 1][1]) == ZERO, "equality.opposite")
        name = next((name for name, factor in value[0] if factor == 1), None)
        if name is None:
            return value, None, None
        return value, name, add(variable(name), value, -1)

    def hyp_number(self, item, index, condition):
        need(1 <= index, condition + "-low")
        need(index <= len(item.hyps), condition + "-high")

    def image(self, value, name, new):
        total = number(value[1])
        for other, factor in value[0]:
            if other == name:
                total = add(total, new, factor)
            elif name in self.file.monos.get(other, ()):
                left, right = (new if side == name else variable(side) for side in self.file.monos[other])
                total = add(total, self.product(left, right, factor), factor)
            else:
                total = add(total, variable(other), factor)
        return total

    def image_or_none(self, value, name, new):
        try:
            return self.image(value, name, new)
        except Refused:
            return None

    def body_hyps_or_images(self, item, body, name, new):
        facts = item.facts()
        missing = body.facts_without_laws() - facts
        if missing:
            images = set()
            if name is not None:
                images = {self.image_or_none(value, name, new) for value in facts}
            need(missing <= images, "equality.hyps")

    def inherited(self, item, body):
        need(body.facts_without_laws() <= item.facts(), "body.hyps")

    def substituted(self, value, name, new, condition):
        total = number(value[1])
        for other, factor in value[0]:
            if other == name:
                total = add(total, new, factor)
                continue
            if other in self.file.apps:
                function, argument = self.file.apps[other]
                if factor_of(argument, name):
                    inner = [kind for kind in names_of(argument) if kind in self.file.apps]
                    need(not inner, condition + ".app-in-app")
                    found = self.applications.get((function, replaced(argument, name, new)))
                    need(found is not None, condition + ".app-declared")
                    if found is None:
                        continue
                    other = found
            total = add(total, variable(other), factor)
        return total

    def only_through_apps(self, value, name, condition):
        for other in names_of(value):
            if other in self.file.apps:
                inner = names_of(self.file.apps[other][1])
                need(not any(kind != name and self.depends(kind, name) for kind in inner), condition + ".nested")
            elif other != name:
                need(not self.depends(other, name), condition + ".through")

    def spec_value(self, function, argument):
        need(argument >= 0, "value.negative")
        need(argument <= ARGUMENT_LIMIT, "value.argument")
        first, second, constant, before, value = self.specs[function]
        if argument <= 0:
            return before
        for step in range(argument - 1):
            before, value = value, first * value + second * before + constant
            need(abs(value) <= NUMBER_LIMIT, "value.bound")
        return value

    def certified(self, item, extra, last=()):
        atoms = [tightened(value) for tag, value in item.hyps]
        atoms += extra + [tightened(negated(item.goal))] + list(last)
        need(len(item.certificate) == len(atoms), item.rule + ".count")
        contradiction(item.certificate, atoms)

    def judge_R1(self, item):
        self.certified(item, [])

    def judge_R2(self, item, first, second, scale, index):
        value, name, new = self.equality(item, first, second)
        body = self.earlier(item, index)
        need(add(add(item.goal, body.goal, -1), value, -scale) == ZERO, "R2.goal")
        self.body_hyps_or_images(item, body, name, new)

    def judge_R12(self, item, first, second, scale, index):
        value, name, new = self.equality(item, first, second)
        body = self.earlier(item, index)
        need(name is not None, "R12.name")
        goal = item.goal if name is None else self.image(item.goal, name, new)
        need(add(add(goal, body.goal, -1), value, -scale) == ZERO, "R12.goal")
        self.body_hyps_or_images(item, body, name, new)

    def judge_R3(self, item, name, *indices):
        need(not declared(self.file, name), "R3.declared")
        need(not any(self.lin_depends(value, name) for tag, value in item.hyps), "R3.hyps-free")
        bodies = [self.earlier(item, index) for index in indices]
        if item.pair is None:
            others = [other for other in names_of(item.goal) if other != name]
            need(not any(self.depends(other, name) for other in others), "R3.goal-plain")
            claims = [item.goal]
            starts = [without(item.goal, name)]
            steps = [add(item.goal, number(factor_of(item.goal, name)))]
            base, step = bodies[:1], bodies[1:]
        else:
            claims = [item.goal, item.pair]
            for claim in claims:
                self.only_through_apps(claim, name, "R3")
            starts = [self.substituted(claim, name, ZERO, "R3") for claim in claims]
            following = add(variable(name), number(1))
            steps = [self.substituted(claim, name, following, "R3") for claim in claims]
            base, step = [bodies[0], bodies[2]], [bodies[1], bodies[3]]
        need(base[0].goal == starts[0], "R3.base-goal")
        need(step[0].goal == steps[0], "R3.step-goal")
        if item.pair is not None:
            need(base[1].goal == starts[1], "R3.pair-base-goal")
            need(step[1].goal == steps[1], "R3.pair-step-goal")
        for body in base:
            self.inherited(item, body)
        allowed = item.facts() | set(claims) | {variable(name)}
        for body in step:
            self.exact_hyps(body, allowed, "R3")

    def exact_hyps(self, body, allowed, condition):
        need(body.facts_without_laws() <= allowed, condition + ".extra-hyp")
        need(allowed <= body.facts(), condition + ".missing-hyp")

    def judge_R4(self, item, name, bound, index):
        need(not declared(self.file, name), "R4.declared")
        need(not any(self.lin_depends(value, name) for tag, value in item.hyps), "R4.hyps-free")
        need(not self.lin_depends(bound, name), "R4.bound-free")
        body = self.earlier(item, index)
        need(body.goal == item.goal, "R4.goal")
        below = add(add(bound, number(-1)), variable(name), -1)
        self.exact_hyps(body, item.facts() | {variable(name), below}, "R4")

    def judge_R5(self, item, split, first, second):
        facts = item.facts()
        for index, case in ((first, split), (second, negated(split))):
            body = self.earlier(item, index)
            need(body.goal == item.goal, "R5.goal")
            for tag, value in body.hyps:
                need(value in facts or value == case or tag == "cell" or tag == "law", "R5.hyp")

    def judge_R9(self, item, *arguments):
        names = [word for word in arguments if isinstance(word, str)]
        for name in names:
            need(name in self.file.apps, "R9.app")
        if len(names) == 1:
            self.certified(item, self.base_facts(item, names[0]))
        elif len(names) == 2:
            self.certified(item, self.equal_facts(item, *arguments))
        else:
            self.certified(item, self.recurrence_facts(item, *names))

    def base_facts(self, item, name):
        need(name in names_of(item.goal), "R9.in-goal")
        facts = []
        for other in names_of(item.goal):
            if other in self.file.apps:
                facts += self.value_facts(other)
        return facts

    def value_facts(self, name):
        function, argument = self.file.apps[name]
        need(not argument[0], "R9.constant-argument")
        value = number(self.spec_value(function, argument[1]))
        return [add(variable(name), value, -1), add(value, variable(name), -1)]

    def equal_facts(self, item, left, right, first, second):
        function, argument = self.file.apps[left]
        other_function, other_argument = self.file.apps[right]
        need(function == other_function, "R9.same-function")
        self.hyp_number(item, first, "R9.first")
        self.hyp_number(item, second, "R9.second")
        value = item.hyps[first - 1][1]
        need(value == add(argument, other_argument, -1), "R9.equal-arguments")
        need(add(value, item.hyps[second - 1][1]) == ZERO, "R9.opposite")
        facts = [add(variable(left), variable(right), -1), add(variable(right), variable(left), -1)]
        if not other_argument[0]:
            facts += self.value_facts(right)
        return facts

    def recurrence_facts(self, item, top, middle, low):
        function, argument = self.file.apps[low]
        for name, step in ((middle, 1), (top, 2)):
            other_function, other_argument = self.file.apps[name]
            need(other_function == function, "R9.one-function")
            need(other_argument == add(argument, number(step)), "R9.step")
        need(argument in item.facts(), "R9.not-negative")
        first, second, constant = self.specs[function][:3]
        value = add(add(variable(top), variable(middle), -first), variable(low), -second)
        value = add(value, number(-constant))
        return [value, add(ZERO, value, -1)]

    def judge_R11(self, item, name, index, new):
        body = self.earlier(item, index, ("R3", "R4"))
        need(body.arguments[0] == name, "R11.variable")
        need(not factor_of(new, name), "R11.value-plain")
        need(not any(other in self.file.apps for other in names_of(new)), "R11.value-app")
        need(not any(other in self.file.monos for other in names_of(new)), "R11.value-mono")
        facts = item.facts()
        need(new in facts, "R11.not-negative")
        if body.rule == "R4":
            need(add(add(body.arguments[1], number(-1)), new, -1) in facts, "R11.below")
        self.inherited(item, body)
        self.only_through_apps(body.goal, name, "R11")
        for other in names_of(body.goal):
            argument = self.file.apps.get(other, (None, ZERO))[1]
            if factor_of(argument, name):
                need(not any(kind in self.file.monos for kind in names_of(argument)), "R11.mono-in-app")
        need(item.goal == self.substituted(body.goal, name, new, "R11"), "R11.goal")

    def judge_R13(self, item, rest, root):
        need(rest >= 0, "R13.rest")
        square = self.product(root, root, -1)
        need(add(item.goal, square, -1) == number(rest), "R13.goal")

    def judge_R14(self, item, case, direction, old, new):
        region, before, place = self.file.cells[old]
        other_region, after, other_place = self.file.cells[new]
        need(region == other_region, "R14.region")
        need(place == other_place, "R14.index")
        need((region, before) in self.file.stores, "R14.store")
        need(after == before + 1, "R14.version")
        index, value = self.file.stores[region, before]
        if index[0]:
            facts = item.facts()
            for fact in self.case_facts(item):
                need(fact in facts, "R14.case-fact")
        else:
            need(not place[0], "R14.constant-index")
            order = (place[1] > index[1]) + 2 * (place[1] == index[1])
            need(case == order, "R14.constant-case")
        claim = add(variable(new), value if case == 2 else variable(old), -1)
        need(item.goal == (add(ZERO, claim, -1) if direction else claim), "R14.goal")

    def judge_R15(self, item, direction, name):
        region, version, count = self.file.rapps[name]
        claim = variable(name)
        for position in range(count):
            read = self.reads.get((region, version, number(position)))
            need(read is not None, "R15.cell")
            if read is not None:
                claim = add(claim, variable(read), -1)
        need(item.goal == (add(ZERO, claim, -1) if direction else claim), "R15.goal")

    def judge_R16(self, item, first, second):
        self.hyp_number(item, first, "R16.first")
        self.hyp_number(item, second, "R16.second")
        need(len(item.certificate) == len(item.hyps) + 2, "R16.count")
        left, right = item.hyps[first - 1][1], item.hyps[second - 1][1]
        result = self.product(left, right, item.certificate[-1])
        entries = sum(len(value[0]) for tag, value in item.hyps) + len(item.goal[0])
        entries += (len(left[0]) + 1) * (len(right[0]) + 1) - 1
        limit(entries <= ENTRY_LIMIT, "R16.entries")
        self.certified(item, [], [result])

    def judge_R17(self, item, law, *arguments):
        if law in ("min_eq_left", "min_eq_right"):
            direction, name = arguments
            left, right = self.file.ghosts[name][1]
            same, other = (left, right) if law == "min_eq_left" else (right, left)
            condition = add(other, same, -1)
            goal = add(same, variable(name), -1) if direction else add(variable(name), same, -1)
        else:
            name, *power = arguments
            value = self.file.ghosts[name][1][0]
            condition = add(value, number(-1))
            goal = variable(name)
            if law in POWER_LAWS:
                function, argument = self.file.apps[power[0]]
                need(self.specs[function] == POWER_OF_TWO, "R17.power-of-two")
                above = law == "lt_pow2_ilog2"
                need(argument == add(variable(name), number(int(above))), "R17.argument")
                goal = add(value, variable(power[0]), -1)
                goal = negated(goal) if above else goal
        need(condition in item.facts(), "R17.condition")
        need(item.goal == goal, "R17.goal")


def summed(pairs):
    total = {}
    for value, scale in pairs:
        for product, factor in value.items():
            total[product] = total.get(product, 0) + scale * factor
    total = {product: factor for product, factor in total.items() if factor}
    need(all(abs(factor) <= NUMBER_LIMIT for factor in total.values()), "form.coefficient")
    need(all(len(product) <= ATOM_LIMIT for product in total), "form.atoms")
    need(len(total) <= PRODUCT_LIMIT, "form.products")
    return total


def plus(left, right, scale=1):
    return summed([(left, 1), (right, scale)])


def times(left, right):
    return summed([({tuple(sorted(product + other)): factor}, scale) for product, factor in left.items() for other, scale in right.items()])


ONE = {(): 1}


class Counter:
    def __init__(self, file):
        self.file = file
        self.numbers, self.known, self.clauses, self.atoms = {}, {}, {}, []

    def atom(self, kind, values):
        key = kind, frozenset(frozenset(value.items()) for value in values)
        if key not in self.numbers:
            self.numbers[key] = len(self.atoms)
            self.atoms.append((kind, values, {kind[1]} if kind[0] == "name" else self.names(*values)))
        return {(self.numbers[key],): 1}

    def names(self, *values):
        return {name for value in values for product in value for atom in product for name in self.atoms[atom][2]}

    def least(self, left, right):
        gap = {product: right.get(product, 0) - left.get(product, 0) for product in {*left, *right, ()}}
        if any(factor for product, factor in gap.items() if product):
            return self.atom("min", (left, right))
        return left if gap[()] >= 0 else right

    def normal(self, value):
        return summed([(ONE, value[1])] + [(self.meaning(name), factor) for name, factor in value[0]])

    def meaning(self, name):
        file = self.file
        if name not in self.known:
            if name in file.monos:
                self.known[name] = times(*(self.meaning(side) for side in file.monos[name]))
            else:
                kind, forms = (("app", file.apps[name][0]), file.apps[name][1:]) if name in file.apps else file.ghosts.get(name, (("name", name), ()))
                self.known[name] = self.made(kind, [self.normal(value) for value in forms])
        return self.known[name]

    def made(self, kind, values):
        return self.least(*values) if kind == "min" else self.atom(kind, values)

    def placed(self, value, images, done):
        pairs = []
        for product, factor in value.items():
            image = ONE
            for atom in product:
                if atom not in done:
                    kind, values, names = self.atoms[atom]
                    done[atom] = images[kind[1]] if kind[0] == "name" else self.made(kind, [self.placed(inner, images, done) for inner in values])
                image = times(image, done[atom])
            pairs.append((image, factor))
        return summed(pairs)

    def run(self):
        for block in self.file.blocks:
            self.place = "head"
            try:
                self.judge(block)
            except Refused:
                return "error: the cost of `%s` is not shown: %s\n" % (block.name, self.place)
        return ""

    def judge(self, block):
        need((block.least, block.name) not in self.clauses, "head.once")
        self.block, self.bounds, self.selfs, self.used = block, [None], [0], set()
        clause = self.closed_form(block.clause)
        for number, (kind, *words) in enumerate(block.parts, 1):
            self.place = "part %d" % number
            for values, value in zip((self.bounds, self.selfs), getattr(self, "shape_" + kind)(*words)):
                values.append(value)
        self.place = "total"
        body = self.use(block.total[0])
        need(len(self.used) == len(block.parts), "total.unused")
        need(self.selfs[block.total[0]] <= 1, "total.selfs")
        if block.depth:
            need(not any(body), "total.constant")
            body = summed([(body, block.depth)])
        self.shown(block.total[1], self.margin(clause, body), True)
        self.clauses[block.least, block.name] = clause, block.parameters

    def use(self, number):
        need(number not in self.used, "part.used")
        self.used.add(number)
        return self.bounds[number]

    def margin(self, value, steps):
        return plus(steps, value, -1) if self.block.least else plus(value, steps, -1)

    def closed_form(self, value):
        value = self.normal(value)
        need(self.names(value) <= set(self.block.parameters), "form.closed")
        return value

    def shown(self, index, want, closed):
        item = self.file.obligations[index - 1]
        need(item.rule != "R3", "shown.not-r3")
        need(item.rule != "R4", "shown.not-r4")
        need(self.normal(item.goal) == want, "shown.goal")
        if closed:
            for tag, value in item.hyps:
                need(tag in ("req", "law"), "shown.tag")
                self.closed_form(value)

    def shape_zero(self):
        return {}, 0

    def shape_one(self):
        return ONE, 0

    def shape_self(self):
        need(self.block.depth >= 1, "self.depth")
        return {}, 1

    def shape_seq(self, left, right):
        return plus(self.use(left), self.use(right)), self.selfs[left] + self.selfs[right]

    def shape_alt(self, left, right, first, second, value):
        value = self.closed_form(value)
        self.shown(first, self.margin(value, self.use(left)), True)
        self.shown(second, self.margin(value, self.use(right)), True)
        return value, max(self.selfs[left], self.selfs[right])

    def repeated(self, body, count):
        need(self.selfs[body] == 0, "loop.selfs")
        return plus(ONE, times(count, plus(self.use(body), ONE))), 0

    def shape_loop(self, body, count):
        return self.repeated(body, summed([(ONE, count)]))

    def shape_iter(self, body, name, first, second, value):
        value = self.closed_form(value)
        self.shown(first, value, True)
        rest = self.margin(value, self.normal(variable(name)))
        self.shown(second, rest if self.block.least else plus(rest, ONE, -1), False)
        return self.repeated(body, value)

    def shape_call(self, name, first, second, *forms):
        need((self.block.least, name) in self.clauses, "call.earlier-block")
        (clause, parameters), (*arguments, value) = self.clauses[self.block.least, name], forms
        need(len(arguments) == len(parameters), "call.arguments")
        value, images = self.closed_form(value), dict(zip(parameters, map(self.normal, arguments)))
        self.shown(first, self.margin(value, self.placed(clause, images, {})), False)
        self.shown(second, value, True)
        return value, 0


def printed(file):
    lines = []
    for word, group in (("spec", file.specs), ("src", file.sources)):
        lines += ["%s %s %d %d %d %d %d" % (word, *value) for value in group]
    lines += ["app %s %s %s" % (name, value[0], show(value[1])) for name, value in file.apps.items()]
    lines += ["%s %s %s" % (kind, name, " | ".join(show(value) for value in values)) for name, (kind, values) in file.ghosts.items()]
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
    for block in file.blocks:
        lines.append("cost " + block.head())
        for number, words in enumerate(block.parts, 1):
            lines.append(" ".join(["part", str(number)] + ["| " + show(word) if isinstance(word, tuple) else str(word) for word in words]))
        lines.append("total %d %d" % block.total)
    return "".join(line + "\n" for line in lines)


def assumed(file):
    seen = dict.fromkeys(hyp for item in file.obligations for hyp in item.hyps if hyp[0] in LISTED_TAGS)
    return "".join("assume %s %s\n" % (tag, show(value)) for tag, value in seen)


def explained(file):
    texts = [item.text for item in file.obligations if not item.accepted]
    return "".join("error: %s\n  --> %s\n   | %s\n   = help: %s\n" % (what, place, note, help_text) for place, what, note, help_text in texts)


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
            fault = Counter(file).run()
            if fault:
                return "refused", "", fault, file
            bounds = "".join("bound %s\n" % block.head() for block in file.blocks)
            return "accepted", assumed(file) + bounds + "proved %d\n" % len(file.obligations), "", file
        return "refused", "", explained(file), file
    except Stop as stop:
        line = stop.line or (reader.position + 1 if reader else 0)
        return stop.verdict, "", "check: line %d: %s: %s\n" % (line, stop.verdict, stop.condition), None


def main():
    sys.setrecursionlimit(5000)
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
