import collections
import os
import sys
from concurrent.futures import ThreadPoolExecutor

import corpus

SPEC = os.path.join(corpus.ROOT, "selfhost", "design", "cost-format.md")
WORDS = ("accepted", "refused", "malformed", "limit")


def examples():
    fence = None
    for position, line in enumerate(open(SPEC, encoding="utf-8"), 1):
        line = line.rstrip("\n")
        if line.startswith("```"):
            if fence is None:
                fence, start, lines = line[3:], position, []
            else:
                if fence in WORDS:
                    yield "line %d" % start, fence, corpus.expand(lines)
                fence = None
        elif fence is not None:
            lines.append(line)


def judge(case):
    name, want, data = case
    kernel, checker = corpus.kernel(data), corpus.checker(data)
    faults = []
    for side, got in (("kernel", kernel), ("checker", checker)):
        if got.verdict != want:
            faults.append("%s: %s says %s, want %s" % (name, side, got.verdict, want))
    if not faults and kernel.out != checker.out:
        faults.append("%s: the output differs" % name)
    if not faults and want == "refused" and kernel.err != checker.err:
        faults.append("%s: the refused obligations differ" % name)
    if not faults and want in ("accepted", "refused"):
        left, right = corpus.kernel(data, "--print"), corpus.checker(data, "--print")
        if left.out != right.out or not left.out:
            faults.append("%s: the printed form differs" % name)
    return want, faults


def main():
    cases = list(examples())
    count = collections.Counter()
    fail = 0
    with ThreadPoolExecutor(corpus.JOBS) as pool:
        for want, faults in pool.map(judge, cases):
            count[want] += 1
            fail += bool(faults)
            for fault in faults:
                print("FAIL " + fault)
    print("extension: %s fail=%d" % (" ".join("%s=%d" % (word, count[word]) for word in WORDS), fail))
    return 1 if fail or not cases else 0


if __name__ == "__main__":
    sys.exit(main())
