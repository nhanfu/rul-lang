from math import gcd

from witness import lin_text

POOL = ["a", "b", "c", "d", "i", "j", "k", "n", "p", "q", "s", "t", "u", "v", "w", "x", "y", "z", "A", "Z", "_m", "$1", "#2", "i#3"]


def plus(*parts):
    terms, constant = {}, 0
    for scale, (names, value) in parts:
        for name, factor in names.items():
            terms[name] = terms.get(name, 0) + scale * factor
        constant += scale * value
    return {name: factor for name, factor in terms.items() if factor}, constant


def var(name, factor=1, constant=0):
    return {name: factor}, constant


def const(value):
    return {}, value


def minus(value):
    return plus((-1, value))


def opposite(value):
    return plus((-1, value), (1, const(-1)))


class Seed:
    def __init__(self, random):
        self.random = random
        self.names = random.sample(POOL, len(POOL))
        self.head = {"spec": [], "src": [], "app": [], "mono": [], "rapp": [], "cell": [], "store": []}
        self.body = []
        self.count = 0
        self.products = {}

    def fresh(self, count):
        taken, self.names = self.names[:count], self.names[count:]
        return taken

    def mono(self, left, right):
        key = frozenset((left, right))
        if key not in self.products:
            name = "mono$%d$%s$%s" % (len(left), left, right)
            self.head["mono"].append("mono %s %s %s" % (name, left, right))
            self.products[key] = name
        return self.products[key]

    def spec(self, name, *numbers):
        words = " ".join(str(value) for value in numbers)
        self.head["spec"].append("spec %s %s" % (name, words))
        self.head["src"].append("src %s %s" % (name, words))

    def app(self, name, function, argument):
        self.head["app"].append("app %s %s %s" % (name, function, lin_text(*argument)))

    def cell(self, name, region, version, index):
        self.head["cell"].append("cell %s %s %d %s" % (name, region, version, lin_text(*index)))

    def store(self, region, version, index, value):
        self.head["store"].append("store %s %d %d %s %s" % (region, version, version + 1, index, lin_text(*value)))

    def rapp(self, name, region, version, count):
        self.head["rapp"].append("rapp %s %s %d %d" % (name, region, version, count))

    def claim(self, hyps, goal, rule, pair=None):
        self.count += 1
        self.body += ["obligation %d" % self.count, "at f:%d" % self.count, "what w%d" % self.count, "note n%d" % self.count, "help h"]
        for hyp in hyps:
            tag, value = hyp if isinstance(hyp[0], str) else ("guard", hyp)
            self.body.append("hyp %s %s" % (tag, lin_text(*value)))
        self.body.append("goal " + lin_text(*goal))
        if pair is not None:
            self.body.append("pair " + lin_text(*pair))
        self.body.append("rule " + " ".join(lin_text(*word) if isinstance(word, tuple) else str(word) for word in rule))
        return self.count

    def text(self):
        order = ("spec", "src", "app", "mono", "rapp", "cell", "store")
        return "".join(line + "\n" for kind in order for line in self.head[kind]) + "".join(line + "\n" for line in self.body)


def seed_r1(s):
    r = s.random
    x, y = s.fresh(2)
    p, q, a, b = r.randint(1, 5), r.randint(1, 5), r.randint(-4, 4), r.randint(-4, 4)
    m = r.randint(1, 4)
    divisor = gcd(p, q)
    hyps = [var(x, m, -m * a + r.randrange(m)), var(y, 1, -b)]
    s.claim(hyps, ({x: p, y: q}, -(p * a + q * b) + r.randrange(2)), ["R1", p // divisor, q // divisor, 1])


def equality(s):
    left, right, other = s.fresh(3)
    shift = s.random.randint(-3, 3)
    first = min(left, right)
    if first == right:
        left, right = right, left
    return left, right, other, plus((1, var(left)), (-1, var(right, 1, shift))), shift


def seed_r2(s):
    r = s.random
    left, right, other, same, shift = equality(s)
    t, scale = r.randint(-3, 3), r.randint(-3, 3)
    base = var(right, 1, t)
    body = s.claim([base, var(other)], base, ["R1", 1, 0, 1])
    source = var(left, 1, t - shift)
    goal = plus((1, base), (scale, same))
    s.claim([same, minus(same), source, var(other)], goal, ["R2", 1, 2, scale, body])


def seed_r2_mono(s):
    r = s.random
    left, right, other, same, shift = equality(s)
    old, new = s.mono(left, other), s.mono(right, other)
    base = plus((1, var(new)), (1, var(other, shift)))
    body = s.claim([base], base, ["R1", 1, 1])
    scale = r.randint(-2, 2)
    s.claim([var(old), same, minus(same)], plus((1, base), (scale, same)), ["R2", 2, 3, scale, body])


def seed_r12(s):
    r = s.random
    left, right, other, same, shift = equality(s)
    old, new = s.mono(left, other), s.mono(right, other)
    scale = r.randint(-2, 2)
    base = var(new)
    image = plus((1, var(new)), (1, var(other, shift)))
    slack = r.randint(0, 2)
    body = s.claim([base, var(other, shift), same, minus(same)], plus((1, image), (-scale, same), (1, const(slack))),
                   ["R1", 1, 1 // (abs(shift) or 1) if abs(shift) < 2 else abs(shift), max(-scale, 0), max(scale, 0), 1])
    s.claim([same, minus(same), base, var(other, shift)], var(old, 1, slack), ["R12", 1, 2, scale, body])


def seed_r13(s):
    r = s.random
    x, y = s.fresh(2)
    a, b, c, rest = r.choice([-3, -2, -1, 1, 2, 3]), r.choice([-3, -2, -1, 1, 2, 3]), r.randint(-3, 3), r.randint(0, 3)
    xx, xy, yy = s.mono(x, x), s.mono(*r.choice([(x, y), (y, x)])), s.mono(y, y)
    goal = {xx: a * a, xy: 2 * a * b, yy: b * b, x: 2 * a * c, y: 2 * b * c}, c * c + rest
    s.claim([var(x)] if r.random() < 0.5 else [], goal, ["R13", rest, ({x: a, y: b}, c)])


def seed_r16(s):
    r = s.random
    x, y = s.fresh(2)
    a, b, slack = r.randint(-3, 3), r.randint(-3, 3), r.randint(0, 1)
    goal = plus((1, var(s.mono(x, y))), (1, ({x: -b, y: -a}, a * b + slack)))
    hyps = [var(x, 1, -a), var(y, 1, -b)]
    s.claim(hyps, goal, ["R16"] + r.choice([[1, 2], [2, 1]]) + [0, 0, 1, 1])


def seed_r5(s):
    r = s.random
    x, y = s.fresh(2)
    a = r.randint(-3, 3)
    hyps = [({y: 1, x: -1}, a), ({y: 1, x: 1}, a)]
    split = var(x)
    goal = var(y, 1, a)
    first = s.claim(hyps + [split], goal, ["R1", 1, 0, 1, 1])
    second = s.claim(hyps + [opposite(split)], goal, ["R1", 0, 1, 1, 1])
    s.claim(hyps, goal, ["R5", split, first, second])


def for_all(s):
    r = s.random
    v, n, h = s.fresh(3)
    size = r.randint(1, 5)
    bound = r.choice([const(size), var(n), var(n, 1, size)])
    goal = plus((1, bound), (-1, var(v)), (1, const(r.randint(-1, 1))))
    slack = goal[1] - bound[1]
    free = [var(h, 1, r.randint(0, 2))]
    below = plus((1, bound), (-1, var(v)), (1, const(-1)))
    body = s.claim(free + [var(v), below], goal, ["R1", 0, 0, 1, 1])
    whole = s.claim(free, goal, ["R4", v, bound, body])
    return v, n, h, bound, goal, free, whole, slack


def seed_r4(s):
    for_all(s)


def seed_r11_r4(s):
    r = s.random
    v, n, h, bound, goal, free, whole, slack = for_all(s)
    m = s.fresh(1)[0]
    value = r.choice([var(m), var(m, 1, r.randint(-2, 2)), var(n), const(0)])
    result = plus((1, goal), (1, var(v)), (-1, value))
    s.claim(free + [value, plus((1, bound), (-1, value), (1, const(-1)))], result, ["R11", v, whole, value])


def induction(s):
    r = s.random
    v, h = s.fresh(2)
    a, c = r.randint(0, 4), r.randint(0, 4)
    goal = ({v: a} if a else {}, c)
    free = [var(h, 1, r.randint(0, 2))]
    base = s.claim(free, const(c), ["R1", 0, 1])
    step = s.claim(free + [goal, var(v)], (goal[0], c + a), ["R1", 0, 1, 0, 1])
    return v, a, c, goal, free, s.claim(free, goal, ["R3", v, base, step])


def seed_r3(s):
    induction(s)


def seed_r11_r3(s):
    v, a, c, goal, free, whole = induction(s)
    m = s.fresh(1)[0]
    value = var(m, 1, s.random.randint(-2, 2))
    s.claim(free + [value], plus((1, const(c)), (a, value)), ["R11", v, whole, value])


def pair_induction(s):
    r = s.random
    v, h = s.fresh(2)
    f0, f1, fk, fk1, fk2 = ("f0", "f1", "fk", "fk1", "fk2")
    c1, c2, c0, v0, v1 = r.randint(0, 2), r.randint(0, 2), r.randint(0, 2), r.randint(0, 3), r.randint(0, 3)
    s.spec("fib", c1, c2, c0, v0, v1)
    for name, argument in ((f0, const(0)), (f1, const(1)), (fk, var(v)), (fk1, var(v, 1, 1)), (fk2, var(v, 1, 2))):
        s.app(name, "fib", argument)
    free = [var(h, 1, r.randint(0, 2))]
    g, partner = var(fk), var(fk1)
    base = s.claim(free, var(f0), ["R9", f0, 0, 1, 0, 1])
    pair_base = s.claim(free, var(f1), ["R9", f1, 0, 1, 0, 1])
    hyps = free + [g, partner, var(v)]
    step = s.claim(hyps, var(fk1), ["R1", 0, 0, 1, 0, 1])
    pair_step = s.claim(hyps, var(fk2), ["R9", fk2, fk1, fk, 0, c2, c1, 0, 1, 0, 1])
    whole = s.claim(free, g, ["R3", v, base, step, pair_base, pair_step], partner)
    return v, free, whole


def seed_r3_pair(s):
    pair_induction(s)


def seed_r11_pair(s):
    v, free, whole = pair_induction(s)
    m = s.fresh(1)[0]
    value = var(m, 1, s.random.randint(0, 3))
    s.app("fm", "fib", value)
    s.claim(free + [value], var("fm"), ["R11", v, whole, value])


def small_spec(s):
    r = s.random
    numbers = [r.randint(-2, 2) for index in range(5)]
    s.spec("g", *numbers)
    return numbers


def value_of(numbers, argument):
    c1, c2, c0, before, value = numbers
    for step in range(argument):
        before, value = value, c1 * value + c2 * before + c0
    return before


def seed_r9_base(s):
    r = s.random
    numbers = small_spec(s)
    x, w = s.fresh(2)
    first, second = r.sample(range(6), 2)
    s.app("e1", "g", const(first))
    s.app("e2", "g", const(second))
    scale = r.choice([-2, -1, 1, 2])
    left, right = value_of(numbers, first), value_of(numbers, second)
    goal = plus((1, var("e1")), (scale, var("e2")), (1, var(w)), (1, const(-left - scale * right)))
    s.claim([var(w)], goal, ["R9", "e1", 1, 1, 0, max(scale, 0), max(-scale, 0), 1])


def seed_r9_equal(s):
    r = s.random
    numbers = small_spec(s)
    i, j = s.fresh(2)
    if r.random() < 0.5:
        s.app("e1", "g", var(i))
        s.app("e2", "g", var(j, 1, 1))
        same = plus((1, var(i)), (-1, var(j, 1, 1)))
        goal, certificate = r.choice([(({"e1": 1, "e2": -1}, 0), [1, 0]), (({"e1": -1, "e2": 1}, 0), [0, 1])])
        s.claim([same, minus(same)], goal, ["R9", "e1", "e2", 1, 2, 0, 0] + certificate + [1])
    else:
        place = r.randrange(6)
        s.app("e1", "g", var(i))
        s.app("e2", "g", const(place))
        same = var(i, 1, -place)
        value = value_of(numbers, place)
        s.claim([same, minus(same)], var("e1", 1, -value), ["R9", "e1", "e2", 1, 2, 0, 0, 1, 0, 1, 0, 1])


def seed_r9_step(s):
    r = s.random
    c1, c2, c0, v0, v1 = small_spec(s)
    k = s.fresh(1)[0]
    shift = r.randint(-1, 2)
    for name, step in (("e0", 0), ("e1", 1), ("e2", 2)):
        s.app(name, "g", var(k, 1, shift + step))
    side = r.choice([1, -1])
    goal = plus((side, var("e2")), (-side * c1, var("e1")), (-side * c2, var("e0")), (1, const(-side * c0)))
    s.claim([var(k, 1, shift)], goal, ["R9", "e2", "e1", "e0", 0, int(side > 0), int(side < 0), 1])


def region(s):
    r = s.random
    index, place, value = s.fresh(3)
    case = r.randrange(3)
    kind = r.choice(["name", "name", "constant", "read"])
    stored = var(value, 1, r.randint(-2, 2))
    version = r.randint(0, 2)
    numbers = [r.sample(range(3), 2), r.sample(range(3), 2), [r.randrange(3)] * 2][case]
    numbers.sort(reverse=case == 1)
    read, store = numbers
    at = var(index, 1, r.randint(-1, 1)) if kind == "name" else const(read)
    where = str(store) if kind == "constant" else place
    s.cell("r0", "bal", version, at)
    s.cell("r1", "bal", version + 1, at)
    s.store("bal", version, where, stored)
    position = var(place)
    facts = [[plus((1, position), (-1, at), (1, const(-1)))], [plus((1, at), (-1, position), (1, const(-1)))],
             [plus((1, at), (-1, position)), plus((1, position), (-1, at))]][case]
    if kind == "constant":
        facts = []
    old = stored if case == 2 else var("r0")
    return case, facts, plus((1, var("r1")), (-1, old)), old


def seed_r14(s):
    case, facts, claim, old = region(s)
    direction = s.random.randrange(2)
    s.claim(facts, minus(claim) if direction else claim, ["R14", case, direction, "r0", "r1"])


def seed_cell(s):
    case, facts, claim, old = region(s)
    r = s.random
    s.claim(facts, claim, ["R14", case, 0, "r0", "r1"])
    hyps = facts + [("req", old), ("cell", claim)]
    s.claim(hyps, var("r1"), ["R1"] + [0] * len(facts) + [1, 1, 1])
    if r.random() < 0.4 and facts and case != 2:
        other = s.claim([("req", old), var("r1"), opposite(facts[0])], var("r1"), ["R1", 0, 1, 0, 1])
        s.claim([("req", old), var("r1")], var("r1"), ["R5", facts[0], 2, other])


def seed_r15(s):
    r = s.random
    count, version = r.randint(0, 4), r.randrange(2)
    s.rapp("total", "bal", version, count)
    claim = var("total")
    for index in range(count):
        s.cell("c%d" % index, "bal", version, const(index))
        claim = plus((1, claim), (-1, var("c%d" % index)))
    if version:
        s.store("bal", 0, "3", var(s.fresh(1)[0]))
    direction = r.randrange(2)
    whole = minus(claim) if direction else claim
    s.claim([], whole, ["R15", direction, "total"])
    s.claim([("cell", whole)], whole, ["R1", 1, 1])


SEEDS = {
    "R1": [seed_r1], "R2": [seed_r2, seed_r2_mono], "R3": [seed_r3], "R3-pair": [seed_r3_pair], "R4": [seed_r4], "R5": [seed_r5],
    "R9-base": [seed_r9_base], "R9-equal": [seed_r9_equal], "R9-step": [seed_r9_step],
    "R11": [seed_r11_r4, seed_r11_r3, seed_r11_pair], "R12": [seed_r12], "R13": [seed_r13], "R14": [seed_r14],
    "R15": [seed_r15], "R16": [seed_r16], "cell": [seed_cell],
}


def seed_text(maker, random):
    seed = Seed(random)
    maker(seed)
    return seed.text()
