import os
import random
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
RUX = os.path.join(ROOT, "selfhost", "build", "rux")
KERNEL = os.path.join(ROOT, "selfhost", "build", "oblig")
CHECK = os.path.join(ROOT, "selfhost", "crosskernel", "check.py")
RANGE = range(-3, 18)


def number(rng, depth):
    pick = rng.random()
    if depth == 0 or pick < 0.35:
        return rng.choice(["a", "b", "result", "result", str(rng.randrange(0, 6))])
    if pick < 0.55:
        return "%s %s %s" % (number(rng, 0), rng.choice("+-"), number(rng, 0))
    if pick < 0.8:
        return "math::%s(%s, %s)" % (rng.choice(["min", "max"]), number(rng, depth - 1), number(rng, depth - 1))
    if pick < 0.92:
        return "math::ilog2(%s)" % number(rng, depth - 1)
    return "math::pow2(math::ilog2(%s)%s)" % (rng.choice("ab"), rng.choice(["", " + 1"]))


def clause(rng):
    return "%s %s %s" % (number(rng, 2), rng.choice(["<", "<=", "==", ">=", ">", "<="]), number(rng, 2))


def log2(n):
    if n <= 0:
        raise ArithmeticError
    return n.bit_length() - 1


def power(k):
    if k < 0:
        raise ArithmeticError
    return 2 ** k


def holds(text, a, b, result):
    text = text.replace("math::", "").replace("&&", "and").replace("||", "or")
    try:
        return bool(eval(text, {"min": min, "max": max, "ilog2": log2, "pow2": power, "a": a, "b": b, "result": result}))
    except ArithmeticError:
        return None


BODIES = [
    ("  return a\n", lambda a, b: a),
    ("  if a <= b {\n    return a\n  }\n  return b\n", min),
    ("  if a < b {\n    return b\n  }\n  return a\n", max),
    ("  if b < a {\n    return a - 1\n  }\n  return a\n", lambda a, b: a - 1 if b < a else a),
]


def one(seed):
    rng = random.Random(seed)
    needs = rng.choice(["0 <= a && 0 <= b", "1 <= a && 1 <= b", "a <= b && 0 <= a", "a < b", "1 <= a && a <= math::min(b, 9)", "math::max(a, b) <= 5"])
    body, value = rng.choice(BODIES)
    claim = clause(rng)
    if rng.random() < 0.3:
        claim += " || " + clause(rng)
    if "math::" not in claim:
        claim += " || math::min(a, b) < math::min(b, a)"
    text = "cap auto\n\nfn f(a: i64, b: i64) -> i64\n  requires 0 - 1000 <= a && a <= 1000\n  requires 0 - 1000 <= b && b <= 1000\n  requires %s\n  ensures %s\n{\n%s}\n\nentry fn main() -> i64 {\n  return 0\n}\n" % (needs, claim, body)
    made = subprocess.run([RUX, "f.rux", "--oblig"], input=text.encode(), capture_output=True)
    if made.returncode != 0:
        return "unwritten", text, made.stderr.decode()
    done = subprocess.run([KERNEL], input=made.stdout, capture_output=True)
    if b"a law of a ghost function" in done.stderr or done.returncode not in (0, 1):
        return "fault", text, done.stderr.decode()
    true = True
    for a in RANGE:
        for b in RANGE:
            if holds(needs, a, b, 0):
                got = holds(claim, a, b, value(a, b))
                true = true and got is not False
    if done.returncode != 0:
        return ("incomplete" if true else "refused"), text, ""
    if not true:
        return "fault", text, "accepted and false"
    other = subprocess.run([sys.executable, CHECK], input=made.stdout, capture_output=True)
    return ("accepted" if other.returncode == 0 else "fault"), text, other.stderr.decode()


def main():
    count = int(sys.argv[1]) if len(sys.argv) > 1 else 1500
    first = int(sys.argv[2]) if len(sys.argv) > 2 else 0
    totals = {}
    with ThreadPoolExecutor(os.cpu_count()) as pool:
        for verdict, text, note in pool.map(one, range(first, first + count)):
            totals[verdict] = totals.get(verdict, 0) + 1
            if verdict == "fault" and totals[verdict] <= 5:
                print("FAIL\n%s%s" % (text, note))
    names = ("accepted", "refused", "incomplete", "unwritten", "fault")
    print("random ghost: programs=%d %s" % (count, " ".join("%s=%d" % (n, totals.get(n, 0)) for n in names)))
    return 1 if totals.get("fault") or totals.get("accepted", 0) * 20 < count else 0


if __name__ == "__main__":
    sys.exit(main())
