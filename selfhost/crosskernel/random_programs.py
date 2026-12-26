import collections
import multiprocessing
import os
import subprocess
import sys
from concurrent.futures import ProcessPoolExecutor, ThreadPoolExecutor

import corpus

FOLDER = os.path.join(corpus.HERE, "programs")
RUNS = {"fuzz": 300, "fuzz2": 300, "fuzz3": 200, "fuzzeq": 200}
CERTIFICATES = 1200
FIRST = 20261226


def compared(job):
    source, seed = job
    program = GENERATORS[source](seed)
    done = subprocess.run([corpus.RUX, "p.rux", "--oblig-data"], input=program.encode(), capture_output=True)
    if done.returncode:
        return "no obligations", None
    kernel, checker = corpus.kernel(done.stdout), corpus.in_process(CHECK, done.stdout)
    same = kernel.verdict == checker.verdict and kernel.out == checker.out and (kernel.verdict != "refused" or kernel.err == checker.err)
    return kernel.verdict if same else "different", "%s %d: kernel %s, checker %s" % (source, seed, kernel.verdict, checker.verdict)


def execute(name):
    environment = {**os.environ, "BUILD": corpus.BUILD, "RUX_OBLIG_CACHE": "", "J": str(max(1, corpus.JOBS // 4))}
    done = subprocess.run([sys.executable, "-B", os.path.join(FOLDER, name + ".py"), str(FIRST), str(RUNS[name])],
                          capture_output=True, text=True, env=environment)
    return name, done.returncode, (done.stdout.strip().split("\n") or [""])[0], done.stderr


def main():
    global CHECK, GENERATORS
    failed = 0
    CHECK = corpus.module(corpus.CHECKER).check
    sys.path.insert(0, FOLDER)
    GENERATORS = {"fuzz": corpus.module(os.path.join(FOLDER, "fuzz.py"), "fuzz").gen,
                  "fuzz2": corpus.module(os.path.join(FOLDER, "fuzz2.py"), "fuzz2").gen}
    GENERATORS["fuzzeq"] = corpus.module(os.path.join(FOLDER, "fuzzeq.py"), "fuzzeq").gen
    jobs = [(source, FIRST + seed) for seed in range(CERTIFICATES // 3) for source in GENERATORS]
    count = collections.Counter()
    with ProcessPoolExecutor(corpus.JOBS, mp_context=multiprocessing.get_context("fork")) as pool:
        for kind, text in pool.map(compared, jobs, chunksize=16):
            count[kind] += 1
            if kind == "different":
                failed += 1
                print("FAIL random program " + text)
    with ThreadPoolExecutor(4) as pool:
        for name, code, line, err in pool.map(execute, RUNS):
            print("programs %s: %s" % (name, line[:120]))
            if code:
                failed += 1
                print("FAIL programs %s: exit %d %s" % (name, code, err[-300:]))
    print("random programs: certificates=%d accepted=%d refused=%d no obligations=%d fail=%d" % (
        len(jobs), count["accepted"], count["refused"], count["no obligations"], failed))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
