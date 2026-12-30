import os
import random
import re
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, HERE)
import interpret

RUX = os.environ.get("RUX", os.path.join(ROOT, "rux", "build", "rux"))
KERNEL = os.path.join(ROOT, "rux", "build", "oblig")
CHECK = os.path.join(ROOT, "tools", "crosskernel", "check.py")
NEST = 3
TOP = 12
TRIES = 60


def plus(*values):
    known = sum(value for value in values if isinstance(value, int))
    others = [value for value in values if not isinstance(value, int)]
    if not others:
        return known
    return " + ".join(others + [str(known)] * (known != 0))


def times(count, value):
    if isinstance(value, int) and isinstance(count, int):
        return count * value
    return "%s * (%s)" % (count, value)


def larger(left, right):
    if isinstance(left, int) and isinstance(right, int):
        return max(left, right)
    return "imath::max(%s, %s)" % (left, right)


class Maker:
    def __init__(self, rng, callees, constant=False):
        self.rng, self.callees, self.fresh = rng, callees, 0
        self.outer = []
        self.names = [] if constant else ["n", "m"]

    def name(self):
        self.fresh += 1
        return "v%d" % self.fresh

    def value(self, scope):
        return self.rng.choice(scope + ["1", "2", "n", "m"])

    def test(self, scope):
        return "%s %s %s" % (self.value(scope), self.rng.choice(["<", "<=", "==", "!="]), self.value(scope))

    def called(self):
        name, cost = self.rng.choice(self.callees)
        given = self.rng.choice(self.names + ["3", "0"])
        return "%s(%s)" % (name, given), cost.replace("a", given) if isinstance(cost, str) else cost

    def body(self, scope, nest, size):
        lines, costs = [], []
        scope = list(scope)
        for index in range(self.rng.randint(1, size)):
            kind = self.rng.randrange(9)
            if kind < 2:
                name = self.name()
                lines.append("%s %s = %s" % (self.rng.choice(["let", "var"]), name, self.value(scope)))
                costs.append(1)
                scope.append(name)
            elif kind == 2:
                lines.append("r = %s" % self.value(scope))
                costs.append(1)
            elif kind == 3 and self.callees:
                text, cost = self.called()
                lines.append("r = " + text)
                costs.append(plus(cost, 1))
            elif kind < 6 and size > 1:
                left, one = self.body(scope, nest, size - 1)
                right, two = self.body(scope, nest, size - 1) if self.rng.random() < 0.6 else ([], 0)
                lines += ["if %s {" % self.test(scope)] + ["  " + line for line in left] + (["} else {"] + ["  " + line for line in right] if right else []) + ["}"]
                costs.append(plus(1, larger(one, two)))
            elif nest > 0:
                text, cost = self.loop(scope, nest)
                lines += text
                costs.append(cost)
        if not lines:
            return ["r = 1"], 1
        return lines, plus(*costs)

    def loop(self, scope, nest):
        index, count = self.name(), "k%d" % self.fresh
        bound = self.rng.choice(self.names + ["4", "7"])
        fixed = self.rng.randint(1, 9)
        way = self.rng.randrange(4 if self.outer and self.outer[-1] else 3)
        last, most = self.outer[-1] if way == 3 else (None, None)
        under = "(%s - 1)" % bound if bound in "nm" else int(bound) - 1
        top = [under, fixed - 1, under, None][way]
        self.outer.append((index, top) if top is not None else None)
        inside, cost = self.body(scope + [index], nest - 1, 2)
        self.outer.pop()
        inside = ["  " + line for line in inside]
        start = ["var %s = 0" % index]
        step = ["  %s += 1" % index]
        shown = " iterations %s <= %s invariant %s == %s" % (count, bound, count, index)
        if way == 0:
            text = ["while %s < %s @bound(%d)%s {" % (index, bound, TOP, shown)] + inside + step + ["}"]
            return start + text, plus(1, 1, times(bound, plus(cost, 2)))
        if way == 1:
            text = ["while %s < %d @bound(%d) {" % (index, fixed, fixed)] + inside + step + ["}"]
            return start + text, plus(1, 1, times(fixed, plus(cost, 2)))
        if way == 3:
            text = ["while %s < %s @bound(%d) iterations %s <= %s invariant %s == %s {" % (index, last, TOP, count, last, count, index)] + inside + step + ["}"]
            return start + text, plus(1, 1, times(most, plus(cost, 2)))
        shown = " iterations %s <= %s + 1 invariant %s == %s && %s <= %s" % (count, bound, count, index, index, bound)
        text = ["loop @bound(%d)%s {" % (TOP + 1, shown), "  break if %s == %s" % (index, bound)] + inside + step + ["}"]
        return start + text, plus(1, 1, times("(%s + 1)" % bound, plus(cost, 3)))


def program(rng, slack):
    texts, callees = [], []
    for index in range(rng.randint(0, 2)):
        cost = rng.choice(["1", "4", "a + 2", "2 * a * a + 1"])
        name = "g%d" % index
        texts.append("fn %s(a: i64) -> i64\n  requires 0 <= a && a <= %d\n  cost %s\n{\n  return a\n}\n" % (name, TOP, cost))
        callees.append((name, "(%s)" % cost if "a" in cost else int(cost)))
    again = rng.random() < 0.3
    frames = TOP + (1 if callees else 0)  # the frame of a called function counts for @depth
    lines, cost = Maker(rng, callees, again).body([], 1 if again else NEST, 3)
    cost = plus(cost, 2)
    if again:
        lines += ["if 1 < n {", "  r = f(n - 1, m)", "}"]
        cost = "%d * (%s)" % (frames, plus(cost, 2))
    clause = "%s - 1" % cost if slack < 0 else str(cost)
    texts.append("fn f(n: i64, m: i64) -> i64%s\n  requires 1 <= n && n <= %d\n  requires 1 <= m && m <= %d\n  cost %s\n{\n  var r = 0\n%s  return r\n}\n"
                 % (" @depth(%d)" % frames if again else "", TOP, TOP, clause, "".join("  %s\n" % line for line in lines)))
    return "cap auto\n\n" + "\n".join(texts) + "\nentry fn main() -> i64 {\n  return 0\n}\n"


def checked(text):
    for flag in ("--oblig", "--oblig-jumps"):
        made = subprocess.run([RUX, "f.rux", flag], input=text.encode(), capture_output=True)
        if made.returncode == 0:
            kernel = subprocess.run([KERNEL], input=made.stdout, capture_output=True)
            other = subprocess.run([sys.executable, CHECK], input=made.stdout, capture_output=True)
            return kernel.returncode, other.returncode, kernel.stderr.decode()
    return None, None, made.stderr.decode()


def one(seed):
    slack = -(seed % 3 == 0)
    rng = random.Random(seed)
    text = program(rng, slack)
    kernel, other, note = checked(text)
    if kernel is None:
        return "unwritten", text, note
    if (kernel == 0) != (other == 0):
        return "fault", text, "the checkers differ"
    if kernel != 0:
        return ("refused" if slack < 0 else "incomplete"), text, note
    triangle = re.search(r"iterations k\d+ <= v", text)
    if slack < 0 and not triangle:
        return "fault", text, "accepted with 1 less"
    source = interpret.Program(text)
    for turn in range(TRIES):
        given = (rng.randint(1, TOP), rng.randint(1, TOP)) if turn else (TOP, TOP)
        got = interpret.run(source, "f", given)
        if not got.requires or got.clause is None or got.steps > got.clause:
            return "fault", text, "%s at %s" % (got, given)
    return ("tighter" if slack < 0 else "accepted"), text, ""


def main():
    count = int(sys.argv[1]) if len(sys.argv) > 1 else 600
    first = int(sys.argv[2]) if len(sys.argv) > 2 else 0
    totals, shown = {}, 0
    with ThreadPoolExecutor(os.cpu_count()) as pool:
        for verdict, text, note in pool.map(one, range(first, first + count)):
            totals[verdict] = totals.get(verdict, 0) + 1
            if verdict == "fault" or (verdict in sys.argv[3:] and shown < 3):
                shown += 1
                print("%s\n%s%s" % ("FAIL" if verdict == "fault" else verdict, text, note))
    names = ("accepted", "refused", "tighter", "incomplete", "unwritten", "fault")
    print("random cost: programs=%d %s" % (count, " ".join("%s=%d" % (n, totals.get(n, 0)) for n in names)))
    return 1 if totals.get("fault") or totals.get("accepted", 0) * 3 < count else 0


if __name__ == "__main__":
    sys.exit(main())
