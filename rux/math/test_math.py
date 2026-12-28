import os
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor

import table

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
TESTS = os.path.join(HERE, "tests")
BUILD = os.environ.get("BUILD", os.path.join(ROOT, "rux", "build"))
MATH = os.path.join(HERE, "math.rux")
TABLE = os.environ.get("TABLE", os.path.join(ROOT, "doc", "design", "math-library.md"))
LEAN = os.path.join(os.environ.get("LEAN_PROOF", os.path.join(ROOT, "tools", "lean")), "RulSem", "Math.lean")
JOBS = int(os.environ.get("JOBS", os.cpu_count() or 1))
TOP = 2 ** 63 - 1
EXPECTED = {"small": None, "powers": None, "range": [1000001, 19, 0], "caller": [9, 5, 1024], "laws": [5, 3, 7, 5, 1024], "contract": [5, 7, 0]}


def small():
    result = []
    for a in range(-20, 21):
        for b in range(-20, 21):
            result += [min(a, b), max(a, b)]
    for a, b in ((-TOP - 1, TOP), (TOP - 1, TOP), (-TOP - 1, -TOP), (-1, 0)):
        result += [a, b, a, b]
    return result


def powers():
    result = []
    for k in range(63):
        result.append(2 ** k)
        result += [n.bit_length() - 1 for n in (2 ** k - 1, 2 ** k, 2 ** k + 1) if n >= 1]
    return result + [62, 62]


def read(path):
    with open(path, encoding="utf-8") as handle:
        return handle.read()


def cases(name):
    for line in read(os.path.join(TESTS, name)).splitlines():
        yield tuple(cell.replace("\\n", "\n") for cell in line.split(" ~ "))


def compile_program(name, target, *options):
    command = ["sh", os.path.join(BUILD, "rulc"), *options, "--lib=" + os.path.join(ROOT, "rux"), name + ".rux", target]
    return subprocess.run(command, cwd=TESTS, capture_output=True, text=True)


def program(work, name):
    want = EXPECTED[name] or {"small": small, "powers": powers}[name]()
    target = os.path.join(work, name)
    built = compile_program(name, target)
    if built.returncode or built.stderr:
        return name, "not proved: " + built.stderr
    ran = subprocess.run([target], capture_output=True, timeout=60)
    got = [int(line) for line in ran.stdout.split(b"\n") if line.strip(b"-").isdigit()]
    return name, None if got == want and ran.returncode == 0 else "exit %d, %d values, not the expected %d" % (ran.returncode, len(got), len(want))


def refusal(work, name):
    target = os.path.join(work, name)
    built = compile_program(name, target)
    if built.returncode == 0 or "may not meet its requires" not in built.stderr:
        return name, "not refused: " + built.stderr
    compile_program(name, target, "--no-kernel")
    code = subprocess.run([target], capture_output=True, timeout=60).returncode if os.path.exists(target) else None
    return name, None if code == 63 else "without the kernel: exit %s, not 63" % code


def kernel(source):
    command = [os.path.join(BUILD, "rux"), "math.rux", "--module", "--oblig"]
    made = subprocess.run(command, input=source.encode(), capture_output=True)
    if made.returncode:
        return "no obligations: " + made.stderr.decode()
    done = subprocess.run([os.path.join(BUILD, "oblig")], input=made.stdout, capture_output=True)
    return None if done.returncode == 0 else done.stderr.decode()


def mutant(source, case):
    function, old, new = case
    name = "%s: %s -> %s" % case
    body = table.blocks(source).get(function, "")
    if body.count(old) != 1:
        return name, "the text occurs %d times" % body.count(old)
    answer = kernel(source.replace(body, body.replace(old, new)))
    return name, None if answer and answer.startswith("error: ") else answer or "accepted"


def compare(paths):
    command = [sys.executable, os.path.join(HERE, "table.py"), "check", paths["table"], paths["rux"], paths["lean"]]
    return subprocess.run(command, capture_output=True, text=True)


def drift(work):
    done = compare({"table": TABLE, "rux": MATH, "lean": LEAN})
    yield "nothing changed", None if done.returncode == 0 else done.stdout
    if done.returncode:
        return
    for part, old, new in cases("drift.txt"):
        name = "%s: %s -> %s" % (part, old.strip("\n"), new.strip("\n"))
        paths = {"table": TABLE, "rux": MATH, "lean": LEAN}
        text = read(paths[part])
        if text.count(old) != 1:
            yield name, "the text occurs %d times" % text.count(old)
            continue
        paths[part] = os.path.join(work, "changed")
        with open(paths[part], "w", encoding="utf-8") as handle:
            handle.write(text.replace(old, new))
        done = compare(paths)
        yield name, None if done.returncode == 1 and done.stdout.startswith("FAIL ") else "not noticed"


def groups(pool, work):
    yield "programs", lambda: pool.map(lambda name: program(work, name), EXPECTED)
    refused = sorted(name[:-4] for name in os.listdir(TESTS) if name.startswith("refused_"))
    yield "refused", lambda: pool.map(lambda name: refusal(work, name), refused)
    yield "library", lambda: [("math.rux", kernel(read(MATH)))]
    yield "mutants", lambda: pool.map(lambda case: mutant(read(MATH), case), cases("mutants.txt"))
    yield "drift", lambda: drift(work)


def main():
    failed = 0
    with tempfile.TemporaryDirectory() as work, ThreadPoolExecutor(JOBS) as pool:
        for title, results in groups(pool, work):
            count = [0, 0]
            try:
                for name, fault in results():
                    count[bool(fault)] += 1
                    if fault:
                        print("FAIL %s: %s: %s" % (title, name, fault.strip().split("\n")[0]))
            except OSError as fault:
                count[1] += 1
                print("FAIL %s: %s" % (title, fault))
            failed += count[1]
            print("%s: pass=%d fail=%d" % (title, *count))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
