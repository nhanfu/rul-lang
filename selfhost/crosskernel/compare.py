import collections
import os
import re
import sys
from concurrent.futures import ProcessPoolExecutor, ThreadPoolExecutor

import corpus

LIST = os.path.join(corpus.HERE, "agreement.txt")
LINE = re.compile(rb"line (\d+)")


def make(job):
    kind, name = job
    if kind == "file":
        return name, corpus.read(name)
    if kind == "awk":
        return name, corpus.awk_file(name)
    if kind == "merge":
        return name + ":merged", corpus.merge_case(name)
    return name + ":" + kind, corpus.generate(name, kind)


def jobs():
    for name in corpus.tracked("*.oblig"):
        yield "file", name
        if "/tests/proof/merge/" in name:
            yield "merge", name
    for name in corpus.tracked("*/proof/format/*.awk"):
        yield "awk", name
    for name in corpus.tracked("*.rux"):
        for mode in corpus.MODES:
            yield mode, name


def prepare():
    global CHECK
    CHECK = corpus.module(corpus.CHECKER).check


def line_of(result):
    found = LINE.search(result.err)
    return found.group(1) if found else None


def differences(kernel, checker):
    if kernel.verdict != checker.verdict:
        return "verdict"
    if kernel.out != checker.out:
        return "output"
    if kernel.verdict == "refused" and kernel.err != checker.err:
        return "refused obligations"
    return None


def judge(data):
    kernel = corpus.kernel(data)
    checker = corpus.in_process(CHECK, data)
    fault = differences(kernel, checker)
    if not fault and kernel.verdict in ("accepted", "refused"):
        left, right = corpus.kernel(data, "--print"), corpus.in_process(CHECK, data, True)
        if left.verdict not in ("accepted", "exit0") or left.out != right.out:
            fault = "printed form"
    same_line = line_of(kernel) == line_of(checker) or kernel.verdict not in ("malformed", "limit")
    return kernel.verdict, checker.verdict, fault, same_line


def stored_counts():
    count = collections.Counter()
    for line in open(LIST, encoding="utf-8"):
        count[line.split()[1]] += 1
    return count


def main():
    update = "--update" in sys.argv[1:]
    with ThreadPoolExecutor(corpus.JOBS) as pool:
        made = [(name, data) for name, data in pool.map(make, jobs()) if data is not None]
    contents = {}
    for name, data in made:
        contents.setdefault(corpus.digest(data), data)
    keys = sorted(contents, key=lambda key: -len(contents[key]))
    with ProcessPoolExecutor(corpus.JOBS, initializer=prepare) as pool:
        verdicts = dict(zip(keys, pool.map(judge, [contents[key] for key in keys])))
    lines = []
    count = collections.Counter()
    failed = 0
    for name, data in made:
        kernel, checker, fault, same_line = verdicts[corpus.digest(data)]
        lines.append("%s %s %s\n" % (name, kernel, checker))
        count[kernel] += 1
        if checker == "unsupported":
            count["unsupported"] += 1
        if not same_line:
            print("NOTE %s: another line" % name)
        if fault:
            failed += 1
            print("FAIL %s: %s: kernel %s, checker %s" % (name, fault, kernel, checker))
    if update:
        with open(LIST, "w", encoding="utf-8") as handle:
            handle.writelines(sorted(lines))
    elif os.path.exists(LIST):
        for verdict, want in sorted(stored_counts().items()):
            if count[verdict] < want:
                failed += 1
                print("FAIL count: %s %d, stored %d" % (verdict, count[verdict], want))
    else:
        failed += 1
        print("FAIL no stored list")
    print("agreement: files=%d contents=%d accepted=%d refused=%d malformed=%d limit=%d unsupported=%d fail=%d" % (
        len(made), len(contents), count["accepted"], count["refused"], count["malformed"], count["limit"], count["unsupported"], failed))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
