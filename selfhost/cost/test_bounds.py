import os
import re
import shutil
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
RUX = os.path.join(ROOT, "selfhost", "build", "rux")
KERNEL = os.path.join(ROOT, "selfhost", "build", "oblig")
CHECK = os.path.join(ROOT, "selfhost", "crosskernel", "check.py")
BRIDGE = os.path.join(ROOT, "selfhost", "crosskernel", "bridge_cost.py")
sys.path.insert(0, HERE)
import interpret

COUNTER = os.path.join(HERE, "interpret.py")
STEP = re.compile(r"\s+(let |var |return|break|continue|[a-z]\w*(\[[^]]*\])? [-+*]?= |[a-z]\w*\().*[^{]\Z")


def certificate(path, folder):
    with open(path) as f:
        text = f.read()
    for flag in ("--oblig", "--oblig-jumps"):
        made = subprocess.run([RUX, path, flag, "--lib=" + folder], input=text, capture_output=True, text=True)
        if made.returncode == 0:
            return made.stdout
    return None


def python(*args, data=None):
    return subprocess.run([sys.executable, *args], input=data, capture_output=True, text=True)


def bridged(work, source, text):
    path = os.path.join(work, "certificate")
    with open(path, "w") as f:
        f.write(text)
    return python(BRIDGE, source, path).stdout.split("\n")[:-1]


def shorter(text):
    lines = text.split("\n")
    costed = body = False
    for number, line in enumerate(lines):
        if line.startswith(("fn ", "entry ")):
            costed = body = False
        costed = costed or line.startswith(("  cost ", "  cost_min "))
        body = body or line == "{"
        if costed and body and STEP.match(line):
            yield number, "\n".join(lines[:number] + lines[number + 1:])


def arms(text):
    lines = text.split("\n")
    for number, line in enumerate(lines):
        if line.endswith("=> {") and lines[number + 1].strip() != "}":
            stop = lines.index(line[:len(line) - len(line.lstrip())] + "}", number)
            yield number, "\n".join(lines[:number] + lines[stop + 1:])
            if not line.lstrip().startswith("else"):
                yield number, "\n".join(lines[:number + 1] + lines[stop:])


def other_calls(text):
    lines = text.split("\n")
    heads = [("cost min " if line.startswith("cost min ") else "cost ", line) for line in lines if line.startswith("cost ")]
    names = {kind: [line[len(kind):].split(" ")[0] for other, line in heads if other == kind] for kind, line in heads}
    blocks = []
    for number, line in enumerate(lines):
        words = line.split(" ")
        if words[0] == "cost":
            blocks = names["cost min " if line.startswith("cost min ") else "cost "]
        if words[0] != "part" or words[2] != "call":
            continue
        changes = [" ".join(words[:3] + [name] + words[4:]) for name in blocks if name != words[3]]
        if line.count(" | ") > 1:
            changes.append(re.sub(r" \| [^|]* \| ", " | ", line, count=1))
        for change in changes:
            yield number, "\n".join(lines[:number] + [change] + lines[number + 1:])


def one(name):
    path = os.path.join(HERE, name + ".rux")
    folder = os.path.dirname(path)
    faults, count = [], dict(blocks=0, runs=0, fewer=0, more=0, calls=0)
    with tempfile.TemporaryDirectory() as work:
        text = certificate(path, folder)
        if text is None:
            return ["no certificate"], count
        blocks = len(re.findall(r"^cost ", text, re.M))
        found = bridged(work, path, text)
        count["blocks"] = len(found)
        if len(found) != blocks or any(not line.endswith(": ok") for line in found):
            faults.append("bridge: " + "; ".join(found))
        if blocks:
            steps = python(COUNTER, path)
            count["runs"] = len(re.findall(r"runs=", steps.stdout))
            if steps.returncode != 0 or count["runs"] != blocks:
                faults.append("steps: " + steps.stdout)
        for number, other in other_calls(text):
            count["calls"] += 1
            answer = bridged(work, path, other)
            if not any("FAIL" in line for line in answer):
                faults.append("certificate line %d has another call, the bridge says: %s" % (number + 1, "; ".join(answer)))
        with open(path) as f:
            source = f.read()
        for module in set(re.findall(r"^use (\w+)\.", source, re.M)):
            shutil.copytree(os.path.join(folder, module), os.path.join(work, module))
        changed = os.path.join(work, "changed.rux")
        for number, less in [*shorter(source), *arms(source)]:
            with open(changed, "w") as f:
                f.write(less)
            made = certificate(changed, folder)
            for way, answer in (("more", bridged(work, changed, text)), ("fewer", bridged(work, path, made) if made else None)):
                if answer is None:
                    continue
                count[way] += 1
                if not any("FAIL" in line for line in answer):
                    faults.append("line %d left out, the bridge says: %s" % (number + 1, "; ".join(answer)))
    return faults, count


def worst():
    with open(os.path.join(HERE, "sort", "worst.txt")) as f:
        rows = [line.split() for line in f]
    faults, tight = [], 0
    for name, size, order, steps in rows:
        with open(os.path.join(HERE, "sort", name + ".rux")) as f:
            program = interpret.Program(f.read())
        values = [int(value) for value in order.split(",")]
        got = interpret.run(program, name.partition("_")[2], (int(size),), {"a": values})
        if got.steps != int(steps) or got.clause is None or got.steps > got.clause:
            faults.append("%s at size %s: %d steps, not %s, and the clause is %s" % (name, size, got.steps, steps, got.clause))
        tight += got.steps == got.clause
    print("named inputs: runs=%d reach the clause=%d fail=%d" % (len(rows), tight, len(faults)))
    return faults


def main():
    named = worst()
    for fault in named:
        print("FAIL " + fault)
    with open(os.path.join(HERE, "cases.txt")) as f:
        names = [line.split(" ")[0] for line in f if line.split(" ")[1].strip().isdigit()]
    names = [name for name in names if not name.startswith("ghost/")]
    totals, bad = dict(blocks=0, runs=0, fewer=0, more=0, calls=0), 0
    with ThreadPoolExecutor(os.cpu_count()) as pool:
        for name, (faults, count) in zip(names, pool.map(one, names)):
            for fault in faults:
                print("FAIL %s: %s" % (name, fault))
            bad += bool(faults)
            for key in totals:
                totals[key] += count[key]
    print("cost bounds: programs=%d bridged=%d counted=%d caught: certificate with a step less=%d source with a step less=%d another call=%d fail=%d"
          % (len(names), totals["blocks"], totals["runs"], totals["fewer"], totals["more"], totals["calls"], bad))
    return 1 if bad or named or not totals["fewer"] else 0


if __name__ == "__main__":
    sys.exit(main())
