import os
import stat
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor

import corpus

GATE = os.path.join(corpus.ROOT, "selfhost", "check_crosskernel.sh")
SOURCE = os.path.join(corpus.HERE, "check.py")


def changed(old, new):
    text = open(SOURCE, encoding="utf-8").read()
    if text.count(old) != 1:
        raise SystemExit("trials: the text occurs %d times: %s" % (text.count(old), old))
    return text.replace(old, new)


def tools():
    first = '        return "refused", "", explained(file), file\n'
    every = 'return "accepted", assumed(file) + "proved %d\\n" % len(file.obligations), "", file\n'
    yield "a checker with a wrong sign", "CHECKER", changed(
        "terms[name] = terms.get(name, 0) + scale * factor", "terms[name] = terms.get(name, 0) - scale * factor")
    yield "a checker with a missing rule", "CHECKER", changed("def judge_R12(", "def missing_R12(")
    yield "a checker that accepts everything", "CHECKER", changed(first, "        " + every)
    yield "a kernel that accepts everything", "KERNEL", (
        "#!/bin/sh\nif [ $# -gt 0 ]; then exec '%s' \"$@\"; fi\nn=$(grep -ac '^obligation ')\necho \"proved $n\"\n" % corpus.KERNEL)
    yield "a generator that leaves out a store line", "RUX", (
        "#!/bin/sh\ncase $1 in\n  ok_g12_02_last_elem.rux) '%s' \"$@\" | awk '/^store / && !gone { gone = 1; next } { print }' ;;\n"
        "  *) exec '%s' \"$@\" ;;\nesac\n" % (corpus.RUX, corpus.RUX))


def run(job):
    name, variable, path = job
    environment = {**os.environ, "JOBS": str(max(1, corpus.JOBS // 4)), variable: path}
    return name, subprocess.run(["sh", GATE], env=environment, capture_output=True, text=True)


def main():
    failed = 0
    with tempfile.TemporaryDirectory() as folder:
        jobs = []
        for number, (name, variable, text) in enumerate(tools(), 1):
            path = os.path.join(folder, "tool%d%s" % (number, ".py" if variable == "CHECKER" else ""))
            with open(path, "w", encoding="utf-8") as handle:
                handle.write(text)
            os.chmod(path, os.stat(path).st_mode | stat.S_IXUSR)
            jobs.append((name, variable, path))
        with ThreadPoolExecutor(4) as pool:
            for name, done in pool.map(run, jobs):
                lines = [line for line in done.stdout.split("\n") if line.startswith("FAIL ")]
                parts = [line[10:] for line in lines if line.startswith("FAIL part ")]
                red = done.returncode == 1 and parts
                failed += not red
                print("%s: %s, %d lines of FAIL, parts: %s" % (name, "red" if red else "GREEN", len(lines), ", ".join(parts)), flush=True)
                for line in lines[:2]:
                    print("  " + line[:180])
    print("trials: fail=%d" % failed)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
