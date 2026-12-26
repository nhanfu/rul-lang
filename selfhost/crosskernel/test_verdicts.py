import ast
import os
import sys
from concurrent.futures import ThreadPoolExecutor

import corpus

LIST = os.path.join(corpus.HERE, "recorded.txt")


def cases():
    for line in open(LIST, encoding="utf-8"):
        verdict, name = line.split()
        yield name, verdict, corpus.read(name)
    yield from corpus.examples()


def judge(case):
    name, want, data = case
    got = corpus.checker(data).verdict
    if got == want:
        return "same", None
    if got == "unsupported" and set(corpus.rules(data)) - {"R1"}:
        return "unsupported", None
    return "fail", "%s: %s, want %s" % (name, got, want)


def printed(name):
    data = corpus.read(name)
    got = corpus.checker(data, "--print")
    return got.verdict == "accepted" and got.out == data


def shape():
    source = open(os.path.join(corpus.HERE, "check.py"), encoding="utf-8").read()
    used = set()
    for node in ast.walk(ast.parse(source)):
        if isinstance(node, ast.Import):
            used |= {name.name for name in node.names}
        elif isinstance(node, ast.ImportFrom):
            used.add(node.module)
        elif isinstance(node, ast.Name) and node.id in ("open", "exec", "eval", "__import__"):
            used.add(node.id)
    return sorted(used - {"re", "sys", "math"}), source.count("\n")


def main():
    count = {"same": 0, "unsupported": 0, "fail": 0}
    todo = list(cases())
    with ThreadPoolExecutor(corpus.JOBS) as pool:
        for kind, text in pool.map(judge, todo):
            count[kind] += 1
            if text:
                print("FAIL " + text)
    round_trip = [name for name in corpus.tracked("*.oblig") if "/ir/" in name or "/accept/" in name]
    wrong = [name for name in round_trip if not printed(name)]
    for name in wrong:
        print("FAIL print " + name)
    listed = {line.split()[1] for line in open(LIST, encoding="utf-8")}
    missing = sorted(set(corpus.tracked("*.oblig")) - listed)
    for name in missing:
        print("FAIL not listed " + name)
    print("verdicts: same=%d unsupported=%d fail=%d; print: same=%d fail=%d" % (
        count["same"], count["unsupported"], count["fail"], len(round_trip) - len(wrong), len(wrong)))
    extra, size = shape()
    if extra:
        print("FAIL check.py uses " + ", ".join(extra))
    if size > 1200:
        print("FAIL check.py has %d lines" % size)
    wrong += extra + ["size"] * (size > 1200)
    strict = "--strict" in sys.argv[1:]
    return 1 if count["fail"] or wrong or missing or (strict and count["unsupported"]) else 0


if __name__ == "__main__":
    sys.exit(main())
