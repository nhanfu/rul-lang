import os
import random
import re
import sys
from concurrent.futures import ThreadPoolExecutor

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import interpret
from random_cost import checked, plus, times

TOP = 9
TRIES = 40


def smaller(left, right):
    if isinstance(left, int) and isinstance(right, int):
        return min(left, right)
    return "imath::min(%s, %s)" % (left, right)


class Maker:
    def __init__(self, rng, callees):
        self.rng, self.callees, self.fresh = rng, callees, 0

    def name(self):
        self.fresh += 1
        return "v%d" % self.fresh

    def body(self, scope, nest, size):
        rng, lines, costs, scope = self.rng, [], [], list(scope)
        value = lambda: rng.choice(scope + ["1", "2", "n", "m"])
        for index in range(rng.randint(1, size)):
            kind = rng.randrange(9)
            if kind < 2:
                name = self.name()
                lines.append("let %s = %s" % (name, value()))
                costs.append(1)
                scope.append(name)
            elif kind == 2:
                lines.append("r = " + value())
                costs.append(1)
            elif kind == 3 and self.callees:
                name, cost = rng.choice(self.callees)
                given = rng.choice(["n", "m", "3", "0"])
                lines.append("r = %s(%s)" % (name, given))
                costs.append(plus(1, cost.replace("a", given) if isinstance(cost, str) else cost))
            elif kind < 6 and size > 1:
                left, one = self.body(scope, nest, size - 1)
                right, two = self.body(scope, nest, size - 1) if rng.random() < 0.6 else ([], 0)
                lines += ["if %s %s %s {" % (value(), rng.choice(["<", "=="]), value())] + ["  " + line for line in left]
                lines += ["} else {"] * bool(right) + ["  " + line for line in right] + ["}"]
                costs.append(plus(1, smaller(one, two)))
            elif nest > 0:
                counter, bound, start = self.name(), rng.choice(["n", "m", "4", "7"]), rng.randint(0, 1)
                inside, cost = self.body(scope + [counter], nest - 1, 2)
                lines += ["var %s = %d" % (counter, start), "while %s < %s @bound(%d) {" % (counter, bound, TOP)]
                lines += ["  " + line for line in inside] + ["  %s += 1" % counter, "}"]
                runs = int(bound) - start if bound.isdigit() else "(%s - 1)" % bound if start else bound
                costs.append(plus(2, times(runs, plus(cost, 2))))
        return (lines, plus(*costs)) if lines else (["r = 1"], 1)


def program(rng, extra):
    texts, callees = [], []
    for index in range(rng.randint(0, 2)):
        name, cost = "g%d" % index, rng.choice([1, None, "(3 * a + 4)"])
        clause = "" if cost is None else "  cost_min %s\n" % cost
        body = "  return a\n" if cost == 1 else "  var s = 0\n  var i = 0\n  while i < a @bound(%d) {\n    s = i\n    i += 1\n  }\n  return s\n" % TOP
        texts.append("fn %s(a: i64) -> i64\n  requires 0 <= a && a <= %d\n%s{\n%s}\n" % (name, TOP, clause, body))
        callees.append((name, cost or 0))
    lines, cost = Maker(rng, callees).body([], 3, 3)
    clause = "%s + %d" % (plus(cost, 2), extra)
    texts.append("fn f(n: i64, m: i64) -> i64\n  requires 1 <= n && n <= %d\n  requires 1 <= m && m <= %d\n  cost_min %s\n{\n  var r = 0\n%s  return r\n}\n"
                 % (TOP, TOP, clause, "".join("  %s\n" % line for line in lines)))
    return "cap auto\n\n" + "\n".join(texts) + "\nentry fn main() -> i64 {\n  return 0\n}\n"


def one(seed):
    extra = int(seed % 3 == 0)
    rng = random.Random(seed)
    text = program(rng, extra)
    kernel, other, note = checked(text)
    if kernel is None:
        return "unwritten", text, note
    if (kernel == 0) != (other == 0):
        return "fault", text, "the checkers differ"
    if kernel != 0:
        return ("refused" if extra else "incomplete"), text, note
    if extra and not re.search(r"\bif\b", text):
        return "fault", text, "accepted with 1 more"
    source, returned = interpret.Program(text), 0
    for turn in range(TRIES):
        given = (rng.randint(1, TOP), rng.randint(1, TOP)) if turn else (1, 1)
        got = interpret.run(source, "f", given)
        returned += not isinstance(got.end, str)
        if not got.requires or got.least is None or not isinstance(got.end, str) and got.steps < got.least:
            return "fault", text, "%s at %s" % (got, given)
    if not returned:
        return "fault", text, "no run returned"
    return ("higher" if extra else "accepted"), text, ""


def main():
    count = int(sys.argv[1]) if len(sys.argv) > 1 else 600
    first = int(sys.argv[2]) if len(sys.argv) > 2 else 0
    totals, shown = {}, 0
    with ThreadPoolExecutor(os.cpu_count()) as pool:
        for verdict, text, note in pool.map(one, range(first, first + count)):
            totals[verdict] = totals.get(verdict, 0) + 1
            if verdict == "fault" or verdict in sys.argv[3:] and shown < 3:
                shown += 1
                print("%s\n%s%s" % ("FAIL" if verdict == "fault" else verdict, text, note))
    names = ("accepted", "refused", "higher", "incomplete", "unwritten", "fault")
    print("random cost_min: programs=%d %s" % (count, " ".join("%s=%d" % (name, totals.get(name, 0)) for name in names)))
    return 1 if totals.get("fault") or totals.get("accepted", 0) * 3 < count else 0


if __name__ == "__main__":
    sys.exit(main())
