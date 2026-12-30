import collections
import multiprocessing
import os
import subprocess
import sys
import tempfile
from concurrent.futures import ProcessPoolExecutor, ThreadPoolExecutor

import compare
import corpus
import cost_mutants
import mutate
import random_programs

LEAN = os.environ.get("LEAN_PROOF", os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "tools", "lean")))
CHECKER = os.environ.get("LEAN_CHECKER", os.path.join(LEAN, ".lake", "build", "bin", "crosschecker"))
LIST = os.path.join(corpus.HERE, "lean_agreement.txt")
BATCH = 64
SHOWN = 40


def certificate(job):
    source, seed = job
    done = subprocess.run([corpus.RUX, "p.rux", "--oblig-data"], input=GENERATORS[source](seed).encode(), capture_output=True)
    return "random:%s:%d" % job, None if done.returncode else done.stdout


def generators():
    folder = random_programs.FOLDER
    sys.path.insert(0, folder)
    return {name: corpus.module(os.path.join(folder, name + ".py"), name).gen for name in ("fuzz", "fuzz2", "fuzzeq")}


def python_side(data):
    results = corpus.in_process(CHECK, data), corpus.in_process(CHECK, data, True)
    return results


def parts(data):
    position = 0
    while position < len(data):
        end = data.index(b"\n", position)
        code = int(data[position:end])
        texts = []
        for part in range(2):
            start = data.index(b"\n", end + 1) + 1
            size = int(data[end + 1:start])
            texts.append(data[start:start + size])
            end = start + size - 1
        position = end + 1
        yield corpus.Result(corpus.VERDICTS.get(code, "exit%d" % code), *texts)


def lean_side(names):
    try:
        done = subprocess.run([CHECKER, "--files", *names], capture_output=True)
        results = list(parts(done.stdout)) if done.returncode == 0 else []
    except (OSError, ValueError, IndexError):
        results = []
    if len(results) != 2 * len(names):
        absent = corpus.Result("absent", b"", b"")
        return [(absent, absent)] * len(names) if len(names) == 1 else [lean_side([name])[0] for name in names]
    return list(zip(results[::2], results[1::2]))


def difference(python, lean):
    if python[0].verdict != lean[0].verdict:
        return "verdict"
    if python[0].out != lean[0].out:
        return "output"
    if python[0].verdict == "refused" and python[0].err != lean[0].err:
        return "refused obligations"
    if python[1].verdict != lean[1].verdict or python[1].out != lean[1].out:
        return "printed form"
    return None


def collect(pool):
    with ThreadPoolExecutor(corpus.JOBS) as threads:
        for name, data in threads.map(compare.make, compare.jobs()):
            if data is not None:
                yield "files", name, data
    for name, verdict, data in corpus.examples():
        yield "examples", name, data
    for group in mutate.collect(pool):
        for mutant in group:
            yield mutant.kind, mutant.name, mutant.data
    jobs = [(source, random_programs.FIRST + seed) for seed in range(random_programs.CERTIFICATES // 3) for source in GENERATORS]
    for name, data in pool.map(certificate, jobs, chunksize=16):
        if data is not None:
            yield "random programs", name, data
    yield from cost_mutants.collect(pool)


def main():
    global CHECK, GENERATORS
    CHECK = corpus.module(corpus.CHECKER).check
    GENERATORS = generators()
    if not os.path.exists(CHECKER):
        print("FAIL no Lean checker at " + CHECKER)
        return 1
    failed = 0
    with ProcessPoolExecutor(corpus.JOBS, mp_context=multiprocessing.get_context("fork")) as pool:
        inputs = list(collect(pool))
        contents = {}
        for kind, name, data in inputs:
            contents.setdefault(corpus.digest(data), data)
        keys = list(contents)
        python = dict(zip(keys, pool.map(python_side, contents.values(), chunksize=16)))
    with tempfile.TemporaryDirectory() as folder:
        for key, data in contents.items():
            with open(os.path.join(folder, key), "wb") as handle:
                handle.write(data)
        batches = [keys[start:start + BATCH] for start in range(0, len(keys), BATCH)]
        lean = {}
        with ThreadPoolExecutor(corpus.JOBS) as threads:
            for batch, results in zip(batches, threads.map(lean_side, [[os.path.join(folder, key) for key in batch] for batch in batches])):
                lean.update(zip(batch, results))
    kinds, verdicts = collections.Counter(), collections.Counter()
    for kind, name, data in inputs:
        key = corpus.digest(data)
        kinds[kind] += 1
        verdicts[python[key][0].verdict] += 1
        fault = difference(python[key], lean[key])
        if fault:
            failed += 1
            if failed <= SHOWN:
                print("FAIL %s %s: %s: python %s, lean %s" % (name, key[:12], fault, python[key][0].verdict, lean[key][0].verdict))
    lines = ["%s %d\n" % (name.replace(" ", "-"), count) for table in (kinds, verdicts) for name, count in sorted(table.items())]
    lines.append("contents %d\n" % len(contents))
    if "--update" in sys.argv[1:]:
        with open(LIST, "w", encoding="utf-8") as handle:
            handle.writelines(lines)
    elif not os.path.exists(LIST):
        failed += 1
        print("FAIL no stored counts")
    else:
        found = {line.split()[0]: int(line.split()[1]) for line in lines}
        for line in open(LIST, encoding="utf-8"):
            name, want = line.split()
            if found.get(name, 0) < int(want):
                failed += 1
                print("FAIL count: %s %d, stored %s" % (name, found.get(name, 0), want))
    print("lean agreement: inputs=%d %s fail=%d" % (len(inputs), " ".join(line.strip().replace(" ", "=") for line in lines), failed))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
