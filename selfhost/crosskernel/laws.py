import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
TABLE = os.environ.get("TABLE", os.path.join(ROOT, "selfhost", "design", "math-library.md"))

ACCEPTED = ("min_eq_left", "min_eq_right", "ilog2_nonneg", "pow2_ilog2_le", "lt_pow2_ilog2")
DERIVED = ("min_le_left", "min_le_right", "min_greatest", "max_ge_left", "max_ge_right", "max_least", "max_from_min",
           "pow2_gt", "pow2_succ", "pow2_mono", "le_ilog2", "ilog2_le", "ilog2_mono", "ilog2_half")
USED = ACCEPTED + DERIVED

EDGES = sorted({2 ** power + step for power in range(1, 64) for step in (-1, 0, 1)} - {2 ** 63 + 1})
SMALL = range(-20, 21)
RANGES = {"n": [*range(-64, 65537), *(edge for edge in EDGES if edge > 65536)], "k": [*range(-2, 18), 61, 62, 63], "j": range(-2, 18),
          "a": SMALL, "b": SMALL, "c": SMALL, "r": SMALL}
SPECIAL = {"ilog2_mono": {"a": range(-4, 300), "b": range(-4, 300)},
           "ilog2_only": {"n": [*range(-64, 4097), *EDGES], "r": range(-2, 65)},
           "le_ilog2": {"n": [*range(-64, 4097), *EDGES], "k": range(-2, 65)},
           "ilog2_le": {"n": [*range(-64, 4097), *EDGES], "k": range(-2, 65)}}


class Outside(Exception):
    pass


def table_module():
    spec = importlib.util.spec_from_file_location("law_table", os.path.join(ROOT, "selfhost", "math", "table.py"))
    value = importlib.util.module_from_spec(spec)
    sys.dont_write_bytecode = True
    spec.loader.exec_module(value)
    return value


TEXT = table_module()


def read(path=TABLE):
    return TEXT.read(path)[1]


def low(a, b):
    return a if a < b else b


def high(a, b):
    return b if a < b else a


def power(k):
    if k < 0:
        raise Outside
    value = 1
    for _ in range(k):
        value *= 2
    return value


def logarithm(n):
    if n < 1:
        raise Outside
    k = 0
    value = 2
    while value <= n:
        value *= 2
        k += 1
    return k


FUNCTIONS = {"min": low, "max": high, "pow2": power, "ilog2": logarithm}
SIGNS = {"or": "or", "and": "and", "/": "//"}


def python(tree):
    if tree[0] == "number":
        return str(tree[1])
    if tree[0] == "name":
        return tree[1]
    if tree[0] == "call":
        return "%s(%s)" % (tree[1], ", ".join(python(part) for part in tree[2]))
    if tree[0] == "=>":
        return "(not (%s) or %s)" % (python(tree[1]), python(tree[2]))
    return "(%s %s %s)" % (python(tree[1]), SIGNS.get(tree[0], tree[0]), python(tree[2]))


def text(tree):
    return TEXT.show(tree, {}, lambda node, least: "%s(%s)" % (node[1], ", ".join(text(part) for part in node[2])))


def join(hyps, goal):
    if not hyps:
        return goal
    left = hyps[0]
    for part in hyps[1:]:
        left = ("and", left, part)
    return ("=>", left, goal)


def search(name, tree):
    hyps, goal = TEXT.split(tree)
    names = TEXT.names(tree)
    lines = ["def run(outside):", "    tried = 0"]
    indent = "    "
    left = list(hyps)
    for position, variable in enumerate(names):
        lines.append("%sfor %s in range_%s:" % (indent, variable, variable))
        indent += "    "
        ready = [part for part in left if set(TEXT.names(part)) <= set(names[:position + 1])]
        for part in ready:
            left.remove(part)
        lines += ["%stry:" % indent] + ["%s    if not %s: continue" % (indent, python(part)) for part in ready] + ["%s    pass" % indent,
                  "%sexcept outside: return tried, (%s,)" % (indent, ", ".join(names[:position + 1]))]
    lines += ["%stried += 1" % indent, "%stry: good = %s" % (indent, python(goal)), "%sexcept outside: good = False" % indent,
              "%sif not good: return tried, (%s)" % (indent, "".join(variable + ", " for variable in names)), "    return tried, None"]
    ranges = {**RANGES, **SPECIAL.get(name, {})}
    space = dict({"range_" + variable: ranges[variable] for variable in names}, **FUNCTIONS)
    exec("\n".join(lines), space)
    tried, point = space["run"](Outside)
    if point is None:
        return tried, None
    return tried, " ".join("%s=%d" % pair for pair in zip(names, point)) or "no variable"


def changed(tree):
    if tree[0] == "number":
        yield "constant", ("number", tree[1] + 1)
        if tree[1] > 0:
            yield "constant", ("number", tree[1] - 1)
    elif tree[0] == "call":
        for position, part in enumerate(tree[2]):
            for kind, other in changed(part):
                yield kind, ("call", tree[1], tree[2][:position] + [other] + tree[2][position + 1:])
    elif tree[0] != "name":
        for kind, other in changed(tree[1]):
            yield kind, (tree[0], other, tree[2])
        for kind, other in changed(tree[2]):
            yield kind, (tree[0], tree[1], other)


def strict(tree):
    if tree[0] in ("and", "or", "=>"):
        for position in (1, 2):
            for other in strict(tree[position]):
                yield tuple(other if place == position else part for place, part in enumerate(tree))
    elif tree[0] in ("<=", "=="):
        yield ("<", tree[1], tree[2])
    elif tree[0] == "<":
        yield ("<", ("+", tree[1], ("number", 1)), tree[2])


def loose(tree):
    if tree[0] == "or":
        for position in (1, 2):
            for other in loose(tree[position]):
                yield tuple(other if place == position else part for place, part in enumerate(tree))
    elif tree[0] in ("<", "=="):
        yield ("<=", tree[1], tree[2])


def moved(tree):
    one = ("number", 1)
    two = ("number", 2)
    if tree[0] in ("<=", "<", "=="):
        yield "constant", (tree[0], ("+", tree[1], one), tree[2])
        if tree[0] == "==":
            yield "constant", (tree[0], tree[1], ("+", tree[2], one))
        yield "doubled", (tree[0], ("*", two, tree[1]), tree[2])
        yield "doubled", (tree[0], tree[1], ("*", two, tree[2]))


def wrong(tree):
    hyps, goal = TEXT.split(tree)
    for position in range(len(hyps)):
        yield "removed", join(hyps[:position] + hyps[position + 1:], goal)
        for other in loose(hyps[position]):
            yield "loose", join(hyps[:position] + [other] + hyps[position + 1:], goal)
        for kind, other in changed(hyps[position]):
            yield kind, join(hyps[:position] + [other] + hyps[position + 1:], goal)
    for other in strict(goal):
        yield "strict", join(hyps, other)
    for kind, other in changed(goal):
        yield kind, join(hyps, other)
    for kind, other in moved(goal):
        yield kind, join(hyps, other)


def main():
    for law in read():
        print(law["name"], text(law["tree"]), *search(law["name"], law["tree"]))


if __name__ == "__main__":
    main()
