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
    strict = "--strict" in sys.argv[1:]
    return 1 if count["fail"] or wrong or missing or (strict and count["unsupported"]) else 0


if __name__ == "__main__":
    sys.exit(main())
