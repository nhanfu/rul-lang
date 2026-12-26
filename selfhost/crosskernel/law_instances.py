import collections
import itertools
import sys
from concurrent.futures import ProcessPoolExecutor

import corpus
import laws

UNKNOWN = -7
VALUES = [(n, a, b) for n in (-3, -1, 0, 1, 2, 3, 4, 7, 8, 9, 31, 32, 33) for a, b in ((-2, 5), (0, 0), (3, 3), (4, 1), (1, 2), (2, 1))]
GOOD = (2, 0, 0, 1, 2)
SPECS = (GOOD, (3, 0, 0, 1, 2), (2, 1, 0, 1, 2), (2, 0, 1, 1, 2), (2, 0, 0, 0, 2), (2, 0, 0, 1, 1), (1, 1, 0, 1, 2))


def show(form):
    words = ["%d*%s" % (form[name], name) for name in sorted(form) if name and form[name]]
    if form.get("") or not words:
        words.append(str(form.get("", 0)))
    return " ".join(words)


def add(*parts):
    total = {}
    for scale, form in parts:
        for name, value in form.items():
            total[name] = total.get(name, 0) + scale * value
    return total


def value(form, world):
    return sum(factor * (world[name] if name else 1) for name, factor in form.items())


def recurrence(numbers, k):
    if k < 0:
        return UNKNOWN
    c1, c2, c0, before, now = numbers
    for _ in range(k):
        before, now = now, c1 * now + c2 * before + c0
    return before


def one(name, scale=1):
    return {name: scale}


ONE = {"": 1}


def cases():
    pairs = (({"a": 1}, {"b": 1}), ({"": 3}, {"": 5}), ({"": 5}, {"": 3}), ({"": 4}, {"": 4}), ({"a": 1}, {"a": 1, "": 1}), ({"a": 2, "": -1}, {"b": 1}))
    for (left, right), law, direction, move, bend in itertools.product(pairs, ("min_eq_left", "min_eq_right"), (0, 1), (-1, 0, 1), (None, -1, 0, 1, "turned")):
        side, other = (left, right) if law == "min_eq_left" else (right, left)
        goal = add((1 - 2 * direction, add((1, one("m")), (-1, side))), (move, ONE))
        condition = add((1, other), (-1, side))
        condition = add((-1, condition)) if bend == "turned" else None if bend is None else add((1, condition), (bend, ONE))
        yield GOOD, ("min", left, right), None, condition, goal, "%s %d m" % (law, direction), move == 0 and condition is not None and show(condition) == show(add((1, other), (-1, side)))
    numbers = (one("n"), {"": 1}, {"": 5}, {"": 8}, {"n": 2, "": 1}, {"": 0})
    for argument, move, bend in itertools.product(numbers, (-1, 0, 1), (None, -1, 0, 1)):
        condition = None if bend is None else add((1, argument), (bend - 1, ONE))
        yield GOOD, ("ilog2", argument), None, condition, add((1, one("l")), (move, ONE)), "ilog2_nonneg l", move == 0 and bend == 0
        for law, spec, shift, sign in itertools.product(("pow2_ilog2_le", "lt_pow2_ilog2"), SPECS, (0, 1, 2), (1, -1)):
            goal = add((sign, add((1, argument), (-1, one("p")))), (move - (sign < 0), ONE))
            fits = (shift, sign) == ((0, 1) if law == "pow2_ilog2_le" else (1, -1))
            yield spec, ("ilog2", argument), shift, condition, goal, law + " l p", move == 0 and bend == 0 and spec == GOOD and fits


def text(spec, ghost, shift, condition, goal, rule):
    lines = ["spec pow2 %d %d %d %d %d" % spec, "src pow2 %d %d %d %d %d" % spec]
    if shift is not None:
        lines.append("app p pow2 " + show(add((1, one("l")), (shift, ONE))))
    lines.append("ilog2 l " + show(ghost[1]) if ghost[0] == "ilog2" else "min m %s | %s" % (show(ghost[1]), show(ghost[2])))
    lines += ["obligation 1", "at a", "what w", "note n", "help h"]
    if condition is not None:
        lines.append("hyp guard " + show(condition))
    return "".join(line + "\n" for line in lines + ["goal " + show(goal), "rule R17 " + rule]).encode()


def holds(spec, ghost, shift, condition, goal):
    for n, a, b in VALUES:
        world = {"n": n, "a": a, "b": b}
        if ghost[0] == "min":
            world["m"] = laws.low(value(ghost[1], world), value(ghost[2], world))
        else:
            argument = value(ghost[1], world)
            world["l"] = laws.logarithm(argument) if argument >= 1 else UNKNOWN
            if shift is not None:
                world["p"] = recurrence(spec, world["l"] + shift)
        if (condition is None or value(condition, world) >= 0) and value(goal, world) < 0:
            return False
    return True


def prepare():
    global CHECK
    CHECK = corpus.module(corpus.CHECKER).check


def judge(case):
    spec, ghost, shift, condition, goal, rule, right = case
    data = text(spec, ghost, shift, condition, goal, rule)
    kernel, checker = corpus.kernel(data).verdict, corpus.in_process(CHECK, data).verdict
    true = holds(spec, ghost, shift, condition, goal)
    fault = None
    if kernel != checker:
        fault = "kernel %s, checker %s" % (kernel, checker)
    elif kernel == "accepted" and not true:
        fault = "accepted and false"
    elif (kernel == "accepted") != right:
        fault = "%s, want %s" % (kernel, "accepted" if right else "refused")
    return kernel, true, fault and "%s: %r" % (fault, data.decode())


def main():
    count = collections.Counter()
    fail = 0
    with ProcessPoolExecutor(corpus.JOBS, initializer=prepare) as pool:
        for verdict, true, fault in pool.map(judge, list(cases()), chunksize=16):
            count[verdict, true] += 1
            if fault:
                fail += 1
                if fail < 20:
                    print("FAIL " + fault)
    print("law instances: accepted and true=%d refused and false=%d refused and true=%d fail=%d" % (
        count["accepted", True], count["refused", False], count["refused", True], fail))
    return 1 if fail or not count["accepted", True] else 0


if __name__ == "__main__":
    sys.exit(main())
