import itertools
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))


def lin(text):
    form = {}
    sign = 1
    for word in text.replace("-", " - ").replace("+", " + ").split():
        if word in "+-":
            sign = 1 if word == "+" else -1
            continue
        factor, _, name = word.rpartition("*")
        if name.isdigit():
            form[""] = form.get("", 0) + sign * int(name)
        else:
            form[name] = form.get(name, 0) + sign * int(factor or 1)
        sign = 1
    return {name: value for name, value in form.items() if value}


def add(*parts):
    form = {}
    for scale, part in parts:
        for name, value in part.items():
            form[name] = form.get(name, 0) + scale * value
    return {name: value for name, value in form.items() if value}


def show(form):
    words = ["%d*%s" % (form[name], name) for name in sorted(form) if name]
    if form.get("") or not words:
        words.append(str(form.get("", 0)))
    return " ".join(words)


def tight(form):
    factor = math.gcd(*(value for name, value in form.items() if name)) or 1
    return {name: value // factor for name, value in form.items()}


def certificate(facts, goal):
    rows = [tight(fact) for fact in facts] + [tight(add((-1, goal), (-1, {"": 1})))]
    for top in (1, 2, 4):
        for size in range(1, 6):
            for chosen in itertools.combinations(range(len(rows)), size):
                for scales in itertools.product(range(1, top + 1), repeat=size):
                    total = add(*((scale, rows[place]) for scale, place in zip(scales, chosen)))
                    if set(total) == {""} and total[""] < 0:
                        numbers = [0] * len(rows)
                        for scale, place in zip(scales, chosen):
                            numbers[place] = scale
                        return " ".join(map(str, numbers))
    raise SystemExit("no certificate for " + show(goal))


class File:
    def __init__(self, name, title, *declarations):
        self.name = name
        self.title = title
        self.declarations = declarations
        self.lines = []
        self.count = 0
        self.known = []

    def put(self, hyps, goal, rule, what, pair=None):
        self.count += 1
        self.lines += ["obligation %d" % self.count, "at %s.oblig:1:1" % self.name, "what " + what, "note cannot show %s >= 0" % show(goal), "help " + self.title]
        self.lines += ["hyp %s %s" % (tag, show(form)) for tag, form in hyps] + ["goal " + show(goal)]
        self.lines += ["pair " + show(pair)] if pair is not None else []
        self.lines.append("rule " + rule)
        return self.count

    def r1(self, hyps, goal, what):
        return self.put(hyps, goal, "R1 " + certificate([form for _, form in hyps], goal), what)

    def r9(self, hyps, goal, atoms, facts, what):
        numbers = certificate([form for _, form in hyps] + facts, goal)
        return self.put(hyps, goal, "R9 %s %s" % (atoms, numbers), what)

    def text(self):
        return "".join(line + "\n" for line in [*self.declarations, *self.lines])


POWER = ("spec pow2 2 0 0 1 2", "src pow2 2 0 0 1 2")


def double(top, below):
    fact = lin("%s - 2*%s" % (top, below))
    return [fact, add((-1, fact))]


def induction(file, var, hyps, goal, pair, bases, steps, what):
    return file.put(hyps, goal, "R3 %s %d %d %d %d" % (var, bases[0], steps[0], bases[1], steps[1]), what, pair)


def at_zero(file, goal, atom, values, what):
    facts = []
    for name in sorted(values):
        fact = lin("%s - %d" % (name, values[name]))
        facts += [fact, add((-1, fact))]
    return file.r9([], goal, atom, facts, what)


APPS = ("app p0 pow2 0", "app p1 pow2 1", "app pk pow2 1*k", "app pk1 pow2 1*k 1", "app pk2 pow2 1*k 2")


def by_pairs(file, goals, pairs, what):
    k = ("guard", lin("k"))
    goal, pair = lin(goals[1]), lin(pairs[1])
    bases = [file.r1([], lin(text[0]), what + ": k is 0") if "p" not in text[0] else at_zero(file, lin(text[0]), "p1" if "p1" in text[0] else "p0", {name: value for name, value in (("p0", 1), ("p1", 2)) if name in text[0]}, what + ": k is 0")
             for text in (goals, pairs)]
    steps = []
    for text in (goals, pairs):
        want = lin(text[2])
        hyps = [("inv", goal), ("inv", pair), k]
        if "p" in text[2]:
            steps.append(file.r9(hyps, want, "pk2 pk1 pk", double("pk2", "pk1"), what + ": from k to k + 1"))
        else:
            steps.append(file.r1(hyps, want, what + ": from k to k + 1"))
    return induction(file, "k", [], goal, pair, bases, steps, what)


def positive(file):
    return by_pairs(file, ("p0 - 1", "pk - 1", "pk1 - 1"), ("p1 - 1", "pk1 - 1", "pk2 - 1"), "pow2(k) is at least 1 for every k >= 0")


def double_step(file, sign):
    texts = ("p1 - 2*p0", "pk1 - 2*pk", "pk2 - 2*pk1") if sign > 0 else ("2*p0 - p1", "2*pk - pk1", "2*pk1 - pk2")
    other = ("1", "1", "1")
    return by_pairs(file, texts, other, "pow2(k + 1) is twice pow2(k) for every k >= 0")


def pow2_pos():
    file = File("pow2_pos", "pair induction on k", *POWER, *APPS)
    positive(file)
    return file


def pow2_gt():
    file = File("pow2_gt", "pair induction on k", *POWER, *APPS)
    by_pairs(file, ("p0 - 1", "pk - k - 1", "pk1 - k - 2"), ("p1 - 2", "pk1 - k - 2", "pk2 - k - 3"), "k is below pow2(k) for every k >= 0")
    return file


def pow2_succ():
    file = File("pow2_succ", "pair induction on k", *POWER, *APPS)
    double_step(file, 1)
    double_step(file, -1)
    return file


def grown(file, base, shift, positives, doubled, known):
    v = ("guard", lin("d"))
    place = lin("%s + %d" % (base, shift))
    root = ("guard", place)
    one = file.put([root], lin("q0 - 1"), "R11 k %d %s" % (positives, show(place)), "pow2 is at least 1 here")
    two = file.put([root], lin("q1 - 2*q0"), "R11 k %d %s" % (doubled, show(place)), "pow2 doubles here")
    goal, pair = lin("qd - q0"), lin("qd1 - q0")
    base_goal = file.r1([root], lin("0"), "the difference is 0 at distance 0")
    base_pair = file.r1([root, ("law", lin("q0 - 1")), ("law", lin("q1 - 2*q0"))], lin("q1 - q0"), "pow2 grows by one step")
    where = add((1, place), (1, lin("d")))
    index = file.r1([root, v], where, "the exponent is >= 0")
    hyps = [root, ("inv", goal), ("inv", pair), v]
    step_goal = file.r1(hyps, pair, "the partner is the goal")
    step_pair = file.r9(hyps + [("law", where), ("law", lin("q0 - 1"))], lin("qd2 - q0"), "qd2 qd1 qd", double("qd2", "qd1"), "from d to d + 1")
    return induction(file, "d", [root], goal, pair, (base_goal, base_pair), (step_goal, step_pair), "pow2 does not fall: pow2(x + d) >= pow2(x)")


def growth(base, shift):
    def app(name, extra, with_d):
        form = add((1, lin("%s + %d" % (base, shift + extra))), (1, lin("d" if with_d else "0")))
        return "app %s pow2 %s" % (name, show(form))
    return (app("q0", 0, False), app("q1", 1, False), app("qd", 0, True), app("qd1", 1, True), app("qd2", 2, True))


def pow2_mono():
    file = File("pow2_mono", "induction on the distance", *POWER, *APPS, *growth("j", 0), "app pt pow2 1*t")
    claim = grown(file, "j", 0, positive(file), double_step(file, 1), None)
    file.put([("guard", lin("j")), ("guard", lin("t - j"))], lin("pt - q0"), "R11 d %d %s" % (claim, show(lin("t - j"))), "pow2(j) <= pow2(t) when 0 <= j <= t")
    return file


def above(file, claim, big, small, atom, hyps, what):
    distance = add((1, lin(big)), (-1, lin(small)))
    return file.put(hyps, lin("%s - q0" % atom), "R11 d %d %s" % (claim, show(distance)), what)


def at_least(file, claim, k, power, n, l):
    n1 = ("req", lin("%s - 1" % n))
    know = [n1, ("req", lin(k)), ("req", lin("%s - %s" % (n, power)))]
    goal = lin("%s - %s" % (l, k))
    file.put([n1], lin(l), "R17 ilog2_nonneg %s" % l, "a logarithm is >= 0")
    file.put([n1], lin("q0 - %s - 1" % n), "R17 lt_pow2_ilog2 %s q0" % l, "the next power is above the number")
    same = file.r1(know + [("guard", goal)], goal, "the first case is the claim")
    other = ("guard", add((-1, goal), (-1, {"": 1})))
    root = ("law", lin("%s + 1" % l))
    file.r1([n1, ("law", lin(l))], lin("%s + 1" % l), "the exponent is >= 0")
    file.put([("guard", lin("%s + 1" % l)), other], lin("%s - q0" % power), "R11 d %d %s" % (claim, show(lin("%s - %s - 1" % (k, l)))), "the power at k is not below the one at ilog2 + 1")
    case = file.r1(know + [other, ("law", lin(l)), root, ("law", lin("q0 - %s - 1" % n)), ("law", lin("%s - q0" % power))], goal, "the second case has no number")
    return file.put(know, goal, "R5 %s %d %d" % (show(goal), same, case), "k <= ilog2(n) when 0 <= k and pow2(k) <= n")


def le_ilog2():
    file = File("le_ilog2", "two cases, k <= ilog2(n) or not", *POWER, *APPS, *growth("l", 1), "app pt pow2 1*t", "ilog2 l 1*n")
    claim = grown(file, "l", 1, positive(file), double_step(file, 1), None)
    at_least(file, claim, "t", "pt", "n", "l")
    return file


def ilog2_le():
    file = File("ilog2_le", "two cases, ilog2(n) <= t or not", *POWER, *APPS, *growth("t", 1), "app pl pow2 1*l", "ilog2 l 1*n")
    claim = grown(file, "t", 1, positive(file), double_step(file, 1), None)
    n1 = ("req", lin("n - 1"))
    know = [n1, ("req", lin("t")), ("req", lin("q0 - n - 1"))]
    goal = lin("t - l")
    file.put([n1], lin("n - pl"), "R17 pow2_ilog2_le l pl", "the power is not above the number")
    same = file.r1(know + [("guard", goal)], goal, "the first case is the claim")
    other = ("guard", lin("l - t - 1"))
    file.r1([("req", lin("t"))], lin("t + 1"), "the exponent is >= 0")
    file.put([("guard", lin("t + 1")), other], lin("pl - q0"), "R11 d %d %s" % (claim, show(lin("l - t - 1"))), "the power at ilog2 is not below the one at t + 1")
    case = file.r1(know + [other, ("law", lin("t + 1")), ("law", lin("n - pl")), ("law", lin("pl - q0"))], goal, "the second case has no number")
    file.put(know, goal, "R5 %s %d %d" % (show(goal), same, case), "ilog2(n) <= t when 0 <= t and n < pow2(t + 1)")
    return file


def ilog2_mono():
    file = File("ilog2_mono", "le_ilog2 at k = ilog2(a)", *POWER, *APPS, *growth("l", 1), "app pt pow2 1*t", "ilog2 l 1*b", "ilog2 t 1*a")
    claim = grown(file, "l", 1, positive(file), double_step(file, 1), None)
    at_least(file, claim, "t", "pt", "b", "l")
    a1, order = ("req", lin("a - 1")), ("req", lin("b - a"))
    file.put([a1], lin("t"), "R17 ilog2_nonneg t", "a logarithm is >= 0")
    file.put([a1], lin("a - pt"), "R17 pow2_ilog2_le t pt", "the power is not above the number")
    file.r1([a1, order], lin("b - 1"), "b is at least 1")
    file.r1([a1, order, ("law", lin("a - pt"))], lin("b - pt"), "the power is not above b")
    file.put([a1, order, ("law", lin("b - 1")), ("law", lin("t")), ("law", lin("a - pt")), ("law", lin("b - pt")), ("law", lin("l - t"))], lin("l - t"),
             "R1 0 0 0 0 0 0 1 1", "ilog2(a) <= ilog2(b) when 1 <= a <= b")
    return file


def ilog2_half():
    up = [line.replace(" q", " u").replace("*d", "*e") for line in growth("m", 2)]
    file = File("ilog2_half", "h is n / 2, m is ilog2(h): m + 1 <= ilog2(n) and ilog2(n) <= m + 1", *POWER, *APPS, *growth("l", 1), *up,
                "app pm pow2 1*m", "app pm1 pow2 1*m 1", "app pl pow2 1*l", "ilog2 l 1*n", "ilog2 m 1*h")
    one, two = positive(file), double_step(file, 1)
    back = double_step(file, -1)
    claim = grown(file, "l", 1, one, two, None)
    start = len(file.lines)
    rise = grown(file, "m", 2, one, two, None)
    file.lines[start:] = [rename(line) for line in file.lines[start:]]
    n2, low, high = ("req", lin("n - 2")), ("ssa", lin("n - 2*h")), ("ssa", lin("2*h + 1 - n"))
    base = [n2, low, high]
    h1, n1, m0 = ("law", lin("h - 1")), ("law", lin("n - 1")), ("law", lin("m"))
    file.r1(base, lin("h - 1"), "n / 2 is at least 1")
    file.r1(base, lin("n - 1"), "n is at least 1")
    file.put([("req", lin("h - 1"))], lin("m"), "R17 ilog2_nonneg m", "a logarithm is >= 0")
    file.put([("req", lin("h - 1"))], lin("h - pm"), "R17 pow2_ilog2_le m pm", "the power is not above h")
    file.put([("req", lin("h - 1"))], lin("pm1 - h - 1"), "R17 lt_pow2_ilog2 m pm1", "the next power is above h")
    file.put([("guard", lin("m"))], lin("2*pm - pm1"), "R11 k %d 1*m" % back, "pow2 doubles at m")
    file.r1([("guard", lin("m"))], lin("m + 1"), "the exponent is >= 0")
    file.put([("guard", lin("m + 1"))], lin("u0 - 2*pm1"), "R11 k %d 1*m 1" % two, "pow2 doubles at m + 1")
    file.r1([("guard", lin("m"))], lin("m + 2"), "the exponent is >= 0")
    m1 = ("law", lin("m + 1"))
    file.r1(base + [h1, m0, ("law", lin("h - pm")), ("law", lin("2*pm - pm1"))], lin("n - pm1"), "pow2(m + 1) is at most n")
    below = at_least_at(file, claim)
    know = base + [h1, n1, m0, m1, ("law", lin("m + 2")), ("law", lin("h - pm")), ("law", lin("2*pm - pm1")), ("law", lin("n - pm1"))]
    file.r1(know + [("law", lin("l - m - 1"))], lin("l - m - 1"), "ilog2(n) >= ilog2(n / 2) + 1")
    file.r1(base + [h1, m0, m1, ("law", lin("pm1 - h - 1")), ("law", lin("u0 - 2*pm1"))], lin("u0 - n - 1"), "n is below pow2(m + 2)")
    file.put([("req", lin("n - 1"))], lin("n - pl"), "R17 pow2_ilog2_le l pl", "the power is not above n")
    goal = lin("m + 1 - l")
    other = ("guard", lin("l - m - 2"))
    file.put([("guard", lin("m + 2")), other], lin("pl - u0"), "R11 e %d %s" % (rise, show(lin("l - m - 2"))), "the power at ilog2(n) is not below the one at m + 2")
    upper = base + [h1, n1, m0, m1, ("law", lin("m + 2")), ("law", lin("pm1 - h - 1")), ("law", lin("u0 - 2*pm1")), ("law", lin("u0 - n - 1")), ("law", lin("n - pl"))]
    same = file.r1(base + [("guard", goal)], goal, "the first case is the claim")
    case = file.r1(base + [other] + upper[3:] + [("law", lin("pl - u0"))], goal, "the second case has no number")
    file.put(base, goal, "R5 %s %d %d" % (show(goal), same, case), "ilog2(n) <= ilog2(n / 2) + 1")
    return file


def rename(line):
    head, _, rest = line.partition(" ")
    if head in ("hyp", "goal", "pair", "rule", "note"):
        words = []
        for word in rest.split(" "):
            factor, star, name = word.rpartition("*")
            if name in ("q0", "q1", "qd", "qd1", "qd2"):
                name = "u" + name[1:]
            elif name == "d":
                name = "e"
            words.append(factor + star + name)
        rest = " ".join(words)
        if head != "rule":
            body = rest.split(" ", 1) if head == "hyp" else (None, rest)
            if head != "note":
                rest = (body[0] + " " if body[0] else "") + show(lin_canonical(body[1]))
    return head + " " + rest


def lin_canonical(text):
    form = {}
    for word in text.split(" "):
        factor, _, name = word.rpartition("*")
        form[name if factor else ""] = int(factor or name)
    return form


def at_least_at(file, claim):
    n1 = ("req", lin("n - 1"))
    know = [n1, ("req", lin("m + 1")), ("req", lin("n - pm1"))]
    goal = lin("l - m - 1")
    file.put([n1], lin("l"), "R17 ilog2_nonneg l", "a logarithm is >= 0")
    file.put([n1], lin("q0 - n - 1"), "R17 lt_pow2_ilog2 l q0", "the next power is above the number")
    same = file.r1(know + [("guard", goal)], goal, "the first case is the claim")
    other = ("guard", lin("m - l"))
    file.r1([n1, ("law", lin("l"))], lin("l + 1"), "the exponent is >= 0")
    file.put([("guard", lin("l + 1")), other], lin("pm1 - q0"), "R11 d %d %s" % (claim, show(lin("m - l"))), "the power at m + 1 is not below the one at ilog2 + 1")
    case = file.r1(know + [other, ("law", lin("l")), ("law", lin("l + 1")), ("law", lin("q0 - n - 1")), ("law", lin("pm1 - q0"))], goal, "the second case has no number")
    return file.put(know, goal, "R5 %s %d %d" % (show(goal), same, case), "m + 1 <= ilog2(n)")


def smaller(file):
    results = []
    for side, text in (("a", "a - m"), ("b", "b - m")):
        left, right = ("guard", lin("b - a")), ("guard", lin("a - b - 1"))
        file.put([left], lin("a - m"), "R17 min_eq_left 1 m", "min is a when a <= b")
        file.put([("guard", lin("a - b"))], lin("b - m"), "R17 min_eq_right 1 m", "min is b when b <= a")
        file.r1([right], lin("a - b"), "b <= a in the second case")
        one = file.r1([left, ("law", lin("a - m"))], lin(text), "the case a <= b")
        two = file.r1([right, ("law", lin("a - b")), ("law", lin("b - m"))], lin(text), "the case b < a")
        results.append(file.put([], lin(text), "R5 %s %d %d" % (show(lin("b - a")), one, two), "min(a, b) <= " + side))
    return results


def min_le():
    file = File("min_le", "two cases, a <= b or not", "min m 1*a | 1*b")
    smaller(file)
    return file


def min_greatest():
    file = File("min_greatest", "two cases, a <= b or not", "min m 1*a | 1*b")
    know = [("req", lin("a - c")), ("req", lin("b - c"))]
    left, right = ("guard", lin("b - a")), ("guard", lin("a - b - 1"))
    file.put([left], lin("m - a"), "R17 min_eq_left 0 m", "min is a when a <= b")
    file.put([("guard", lin("a - b"))], lin("m - b"), "R17 min_eq_right 0 m", "min is b when b <= a")
    file.r1([right], lin("a - b"), "b <= a in the second case")
    one = file.r1(know + [left, ("law", lin("m - a"))], lin("m - c"), "the case a <= b")
    two = file.r1(know + [right, ("law", lin("a - b")), ("law", lin("m - b"))], lin("m - c"), "the case b < a")
    file.put(know, lin("m - c"), "R5 %s %d %d" % (show(lin("b - a")), one, two), "c <= min(a, b) when c <= a and c <= b")
    return file


ALL = (pow2_pos, pow2_gt, pow2_succ, pow2_mono, le_ilog2, ilog2_le, ilog2_mono, ilog2_half, min_le, min_greatest)


def main():
    write = "--write" in sys.argv[1:]
    wrong = 0
    for make in ALL:
        file = make()
        path = os.path.join(HERE, file.name + ".oblig")
        if write:
            with open(path, "w", encoding="utf-8") as handle:
                handle.write(file.text())
        elif not os.path.exists(path) or open(path, encoding="utf-8").read() != file.text():
            wrong += 1
            print("FAIL %s.oblig is not the output of make.py" % file.name)
    print("laws/make.py: files=%d fail=%d" % (len(ALL), wrong))
    return 1 if wrong else 0


if __name__ == "__main__":
    sys.exit(main())
