import os
import platform
import re
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor

import test_programs
from test_programs import BUILD, HERE, ROOT, cases, erased, source

WASM = os.path.join(ROOT, "selfhost", "wasm")
NODE = os.environ.get("NODE", "node")
LISTED = os.path.join(HERE, "not_ported.txt")
STEP = re.compile(r"\s+[a-z]\w* [-+*]?= .*[^{]\Z")
TRIAL = "loop/ok_two_loops"
NATIVE = platform.machine() in ("aarch64", "arm64")


def piped(data, *commands):
    for command in commands:
        done = subprocess.run(command, input=data, capture_output=True)
        if done.returncode != 0:
            return None, done.stderr.decode("latin-1").split("\n")[0]
        data = done.stdout
    return data, ""


def image(name, text, backend):
    folder = os.path.dirname(os.path.join(HERE, name))
    tools = [[os.path.join(BUILD, "rux"), name, "--proved", "--lib=" + folder], [os.path.join(BUILD, "asm")], [os.path.join(BUILD, "vfy")]]
    return piped(text.encode(), *tools, [backend])


def wasm_result(path):
    done = subprocess.run([NODE, os.path.join(WASM, "run.js"), path, "--result"], capture_output=True, text=True, errors="replace")
    found = re.search(r"Output_i64=(-?\d+)", done.stdout)
    return found.group(1) if found else "exit code %d: %s" % (done.returncode, done.stderr.strip().split("\n")[-1])


def native_result(path):
    os.chmod(path, 0o755)
    return str(int.from_bytes(subprocess.run([path], capture_output=True).stdout, "little"))


def one(work, target, backend, name, want):
    text = source(name)
    (first, reason), (second, other) = image(name, text, backend), image(name, erased(text), backend)
    if re.search(r"@depth\(", text):
        named = "@depth(N) is not supported by the %s backend" % target
        return "depth", [] if first is None and second is None and named in reason and named in other else ["@depth is not refused by name: " + reason]
    if first is None and second is None and reason == other and reason.startswith("ERR unsupported opcode"):
        return "not ported", []
    if first is None or second is None:
        return "fault", ["does not build: " + (reason or other)]
    if first != second:
        return "fault", ["the program without its ghost clauses has other bytes"]
    if target == "aarch64" and not NATIVE:
        return "not run", []
    path = os.path.join(work, target + name.replace("/", "_"))
    with open(path, "wb") as f:
        f.write(first)
    got = (wasm_result if target == "wasm" else native_result)(path)
    return "run", [] if got == want else ["result %s, not %s" % (got, want)]


def trial(target, backend):
    lines = source(TRIAL).split("\n")
    place = next(number for number, line in enumerate(lines) if STEP.match(line) and number > lines.index("{") + 2)
    less = "\n".join(lines[:place] + lines[place + 1:])
    first, second = image(TRIAL, source(TRIAL), backend)[0], image(TRIAL, erased(less), backend)[0]
    return [] if first and second and first != second else ["a statement less is not seen in the bytes"]


def main():
    rows = [(name, want) for name, want in cases() if want.isdigit()]
    with open(LISTED) as f:
        listed = {tuple(line.split()) for line in f}
    with tempfile.TemporaryDirectory() as work, ThreadPoolExecutor(os.cpu_count()) as pool:
        wasm = os.path.join(work, "backend")
        made = test_programs.run([os.path.join(BUILD, "rulc"), "--no-kernel", "--lib=" + os.path.join(ROOT, "selfhost"), os.path.join(WASM, "wasm.rux"), wasm])
        if made.returncode != 0:
            print("FAIL the wasm backend does not build: " + made.stderr.strip().split("\n")[0])
            return 1
        targets = (("aarch64", os.path.join(BUILD, "a64")), ("wasm", wasm))
        jobs = [(target, name, pool.submit(one, work, target, backend, name, want)) for target, backend in targets for name, want in rows]
        faults = [(target, TRIAL, fault) for target, backend in targets for fault in trial(target, backend)]
        counts, missing = {}, set()
        for target, name, job in jobs:
            kind, found = job.result()
            counts[target, kind] = counts.get((target, kind), 0) + 1
            faults += [(target, name, fault) for fault in found]
            if kind == "not ported":
                missing.add((target, name))
    faults += [(target, name, "not ported, and not in not_ported.txt") for target, name in sorted(missing - listed)]
    faults += [(target, name, "in not_ported.txt, and ported") for target, name in sorted(listed - missing)]
    for fault in faults:
        print("FAIL %s %s: %s" % fault)
    for target, backend in targets:
        print("cost targets: %s: programs=%d %s" % (target, len(rows), " ".join(
            "%s=%d" % (kind.replace(" ", "_"), counts.get((target, kind), 0)) for kind in ("run", "not run", "depth", "not ported", "fault"))))
    print("cost targets: fail=%d" % len(faults))
    return 1 if faults else 0


if __name__ == "__main__":
    sys.exit(main())
