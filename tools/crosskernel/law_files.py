import os
import sys
from concurrent.futures import ThreadPoolExecutor

import corpus

FOLDER = os.path.join(corpus.ROOT, "packages", "math", "laws")


def judge(name):
    with open(os.path.join(FOLDER, name), "rb") as handle:
        data = handle.read()
    kernel, checker = corpus.kernel(data), corpus.checker(data)
    if (kernel.verdict, checker.verdict) != ("accepted", "accepted"):
        return "%s: kernel %s, checker %s" % (name, kernel.verdict, checker.verdict)
    if kernel.out != checker.out or corpus.kernel(data, "--print").out != data or corpus.checker(data, "--print").out != data:
        return "%s: another output" % name
    return None


def main():
    names = sorted(name for name in os.listdir(FOLDER) if name.endswith(".oblig"))
    make = corpus.module(os.path.join(FOLDER, "make.py"), "make_laws")
    listed = sorted(entry.__name__ + ".oblig" for entry in make.ALL)
    faults = ["the files are %s, make.py gives %s" % (names, listed)] if names != listed else []
    if make.main():
        faults.append("a file is not the output of make.py")
    with ThreadPoolExecutor(corpus.JOBS) as pool:
        faults += [fault for fault in pool.map(judge, names) if fault]
    for fault in faults:
        print("FAIL " + fault)
    print("derived laws: files=%d fail=%d" % (len(names), len(faults)))
    return 1 if faults else 0


if __name__ == "__main__":
    sys.exit(main())
