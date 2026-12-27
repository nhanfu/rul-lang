import os
import random
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
BUILD = os.path.join(ROOT, "rux", "build")
RUX = os.environ.get("RUX", os.path.join(BUILD, "rux"))
CHECK = os.path.join(ROOT, "tools", "crosskernel", "check.py")
NAMES = ["x", "y", "z"]
PARTS = ["x <= y", "y <= z", "x <= z", "x + y <= 2 * n", "z <= y + 3", "x * x <= 225", "y * y <= 225"]
CALLS = (0, 1, 2, 3, 7, 15)


def moved(name, count):
    return "%s %s %d" % (name, "-" if count < 0 else "+", abs(count))


def assignment(pick):
    name, other, count = pick.choice(NAMES), pick.choice(NAMES), pick.randint(-2, 3)
    return "%s = %s" % (name, pick.choice([
        moved(other, count), moved("0", count), "(%s + %s) / 2" % (name, other), "m"]))


def condition(pick):
    return "%s %s %s" % (pick.choice(NAMES + ["i"]), pick.choice(["<", "<=", "==", "!="]),
                         pick.choice(NAMES + ["1", "2", "n"]))


def arm(pick, depth):
    lines = [assignment(pick) for _ in range(pick.randint(0, 2))]
    if depth and pick.random() < 0.4:
        return lines + branch(pick, depth - 1)
    if pick.random() < 0.12:
        lines.append(pick.choice(["continue", "break", "break if " + condition(pick)]))
    return lines


def branch(pick, depth):
    lines = ["if %s {" % condition(pick)] + ["  " + line for line in arm(pick, depth)]
    if pick.random() < 0.75:
        lines += ["} else {"] + ["  " + line for line in arm(pick, depth)]
    return lines + ["}"]


def program(seed):
    pick = random.Random(seed)
    parts = ["0 <= " + name for name in NAMES] + [name + " <= n" for name in NAMES] + PARTS
    invariant = " && ".join(pick.sample(parts, pick.randint(1, 4)))
    lines = ["cap auto", "", "fn f(n: i64) -> i64", "  requires 0 <= n && n <= 15", "{", "  var i = 0"]
    lines += ["  var %s = %s" % (name, pick.choice(["0", "n", "1"])) for name in NAMES]
    lines += ["  while i < 12 @bound(12) invariant %s {" % invariant, "    let m = (x + y) / 2"]
    body = [assignment(pick) for _ in range(pick.randint(0, 1))] + ["i += 1"] + branch(pick, 2)
    lines += ["    " + line for line in body] + ["  }", "  return x + y + z", "}", ""]
    lines += ["entry fn main() -> i64 {", "  var s = 0"]
    lines += ["  s += f(%d)" % value for value in CALLS] + ["  return s", "}", ""]
    return "\n".join(lines)


def tool(command, data):
    return subprocess.run(command, input=data, capture_output=True)


def exit_code(text):
    data = tool([RUX, "x.rux", "--proved"], text.encode()).stdout
    for name in ("asm", "vfy", "x64"):
        data = tool([os.path.join(BUILD, name)], data).stdout
    handle, path = tempfile.mkstemp()
    try:
        os.write(handle, data)
        os.close(handle)
        os.chmod(path, 0o755)
        return subprocess.run([path], capture_output=True, timeout=20).returncode
    finally:
        os.unlink(path)


def judge(seed):
    text = program(seed)
    written = tool([RUX, "x.rux", "--oblig-data"], text.encode())
    if written.returncode:
        return "not written", text
    kernel = tool([os.path.join(BUILD, "oblig")], written.stdout)
    if kernel.returncode:
        return ("refused" if b"error: " in kernel.stderr else "malformed"), text
    if tool([sys.executable, CHECK], written.stdout).returncode:
        return "second checker refuses", text
    code = exit_code(text)
    return ("accepted" if code == 0 else "accepted and stops with %d" % code), text


def main():
    count = int(sys.argv[1])
    start = int(sys.argv[2]) if len(sys.argv) > 2 else 0
    seen, wrong = {}, 0
    with ThreadPoolExecutor(os.cpu_count()) as pool:
        for seed, (verdict, text) in enumerate(pool.map(judge, range(start, start + count)), start):
            seen[verdict] = seen.get(verdict, 0) + 1
            if verdict not in ("accepted", "refused"):
                wrong += 1
                if wrong <= 3:
                    print("FAIL seed %d: %s\n%s" % (seed, verdict, text))
    if not seen.get("accepted") or not seen.get("refused"):
        wrong += 1
        print("FAIL no accepted program, or no refused program")
    print("random paths: programs=%d %s fail=%d" % (
        count, " ".join("%s=%d" % item for item in sorted(seen.items())), wrong))
    return 1 if wrong else 0


sys.exit(main())
