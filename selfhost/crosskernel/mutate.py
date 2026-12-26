import collections
import multiprocessing
import random
import sys
from concurrent.futures import ProcessPoolExecutor

import corpus
import seeds
import structure
import weaken
import witness

RANDOM_SEED = 20261226
PER_RULE = 150
UNKNOWN = 6000
LARGE = 20000
NOT_ACCEPTED = ("refused", "malformed", "limit")

Mutant = collections.namedtuple("Mutant", "name rule kind verdict data")


def change_number(word, random):
    return str(int(word) + random.choice([-3, -2, -1, 1, 2, 3]))


def change_lin(words, random, names):
    words = list(words)
    choice = random.randrange(5)
    place = random.randrange(len(words))
    word = words[place]
    if choice <= 1:
        terms, constant = witness.parse_lin(words)
        return witness.lin_text(terms, constant + random.choice([-3, -2, -1, 1, 2, 3])).split(" ")
    if "*" not in word:
        return witness.lin_text(*witness.parse_lin(words[:place] + [change_number(word, random)] + words[place + 1:])).split(" ")
    factor, name = word.split("*", 1)
    if choice == 2:
        factor = str(-int(factor))
    elif choice == 3:
        factor = change_number(factor, random)
    else:
        name = random.choice(names)
    words[place] = factor + "*" + name
    return witness.lin_text(*witness.parse_lin(words)).split(" ")


def names_in(lines):
    found = set()
    for line in lines:
        if line.startswith(("hyp ", "goal ", "app ", "cell ", "store ", "pair ")):
            found |= {word.split("*", 1)[1] for word in line.split(" ") if "*" in word}
    return sorted(found) or ["x"]


def change_line(line, random, names):
    words = line.split(" ")
    kind = words[0]
    if kind == "hyp":
        if random.random() < 0.15:
            words[1] = random.choice(["guard", "cell", "req", "ssa"])
            return " ".join(words)
        return " ".join(words[:2] + change_lin(words[2:], random, names))
    if kind in ("goal", "pair"):
        return " ".join(words[:1] + change_lin(words[1:], random, names))
    if kind in ("app", "cell", "store"):
        head = {"app": 3, "cell": 4, "store": 5}[kind]
        if kind == "store" and random.random() < 0.3:
            words[4] = random.choice(names + ["0", "1", "2"])
            return " ".join(words)
        return " ".join(words[:head] + change_lin(words[head:], random, names))
    if kind == "rapp":
        words[4] = str(random.randrange(5))
        return " ".join(words)
    if kind == "rule" and len(words) > 2:
        place = random.randrange(2, len(words))
        word = words[place]
        if "*" in word:
            words[place] = change_lin([word], random, names)[0]
        elif word.lstrip("-").isdigit():
            words[place] = change_number(word, random).lstrip("-")
        else:
            words[place] = random.choice(names)
        return " ".join(words)
    return None


def blocks(lines):
    starts = [index for index, line in enumerate(lines) if line.startswith("obligation ")]
    return [(start, stop) for start, stop in zip(starts, starts[1:] + [len(lines)])]


def without_hyp(lines, start, stop, random):
    hyps = [index for index in range(start, stop) if lines[index].startswith("hyp ")]
    if not hyps:
        return None
    gone = random.choice(hyps)
    lines = list(lines)
    words = lines[stop - 1].split(" ")
    skip = {"R1": 2, "R16": 4}.get(words[1])
    if skip and len(words) > skip + hyps.index(gone):
        del words[skip + hyps.index(gone)]
        lines[stop - 1] = " ".join(words)
    del lines[gone]
    return lines


def change_text(text, random, rule=None):
    lines = text.split("\n")[:-1]
    names = names_in(lines)
    spans = blocks(lines)
    if not spans:
        return None
    if rule:
        spans = [span for span in spans if lines[span[1] - 1].split(" ")[1] == rule] or spans
        start, stop = spans[-1]
    else:
        start, stop = random.choice(spans)
    choice = random.random()
    if choice < 0.12:
        lines = without_hyp(lines, start, stop, random)
        return lines and "".join(line + "\n" for line in lines)
    if choice < 0.72:
        targets = [index for index in range(start, stop) if lines[index].startswith(("goal ", "pair ", "hyp "))]
    elif choice < 0.87:
        targets = [stop - 1]
    else:
        targets = [index for index, line in enumerate(lines[:blocks(lines)[0][0]]) if not line.startswith(("spec", "src", "mono"))]
    if not targets:
        return None
    place = random.choice(targets)
    try:
        changed = change_line(lines[place], random, names)
    except ValueError:
        return None
    if changed is None or changed == lines[place]:
        return None
    lines[place] = changed
    return "".join(line + "\n" for line in lines)


def family(job):
    label, first = job
    source = random.Random("%s %s %d" % (RANDOM_SEED, label, first))
    makers = seeds.SEEDS[label]
    rule = "R1" if label == "cell" else label.split("-")[0]
    good, bad, unknown, seen = [], [], [], set()
    want = PER_RULE // 3
    for attempt in range(want * 40):
        if len(bad) >= want:
            break
        text = seeds.seed_text(makers[attempt % len(makers)], source)
        if len(good) < 40:
            good.append(text)
        changed = change_text(text, source, rule)
        if changed is None or changed in seen or changed == text:
            continue
        seen.add(changed)
        found = witness.counterexample(changed, source)
        if found and found[1] == rule:
            bad.append(changed)
        elif not found and len(unknown) < want:
            unknown.append(changed)
    return label, good, bad, unknown


def unknown_mutants(random, count):
    texts = []
    for name in corpus.tracked("*.oblig"):
        if "/merge/" not in name and "/format/" not in name:
            texts.append((name, corpus.read(name).decode("latin-1")))
    result = []
    while len(result) < count:
        name, text = random.choice(texts)
        changed = change_text(text, random)
        if changed and changed != text:
            result.append(Mutant("unknown:%s:%d" % (name, len(result)), "any", "unknown", None, changed.encode("latin-1")))
    return result


def collect(pool):
    good, bad, unknown = [], [], []
    for label, kept, wrong, other in pool.map(family, [(label, part) for label in seeds.SEEDS for part in range(3)]):
        good += [Mutant("seed:%s:%d" % (label, len(good)), label, "seed", "accepted", text.encode()) for text in kept]
        bad += [Mutant("values:%s:%d" % (label, len(bad)), label, "values", None, text.encode()) for text in wrong]
        unknown += [Mutant("unknown:%s:%d" % (label, len(unknown)), label, "unknown", None, text.encode()) for text in other]
    for name, rule, verdict, data in structure.cases():
        bad.append(Mutant("structure:" + name, rule, "structure", verdict, data))
    for name, data in structure.accepted():
        good.append(Mutant("edge:" + name, "any", "seed", "accepted", data))
    for name in corpus.tracked("*/tests/proof/mutants/*.oblig"):
        bad.append(Mutant("stored:" + name, "stored", "stored", None, corpus.read(name)))
    unknown += unknown_mutants(random.Random(RANDOM_SEED), UNKNOWN - len(unknown))
    return good, bad, unknown


def both(mutant):
    return corpus.kernel(mutant.data), corpus.in_process(CHECK, mutant.data)


def compare(mutants, pool):
    count = collections.Counter()
    failed = 0
    for mutant, (kernel, checker) in zip(mutants, pool.map(both, mutants, chunksize=32)):
        fault = None
        if mutant.kind == "seed" and (kernel.verdict, checker.verdict) != ("accepted", "accepted"):
            fault = "a right certificate is not accepted"
        elif mutant.kind in ("values", "structure", "stored") and not (
                kernel.verdict in NOT_ACCEPTED and checker.verdict in NOT_ACCEPTED):
            fault = "a wrong certificate is accepted"
        elif mutant.verdict and checker.verdict != mutant.verdict:
            fault = "the verdict is not " + mutant.verdict
        elif {kernel.verdict, checker.verdict} == {"malformed", "limit"} and mutant.kind == "structure":
            count["two faults in one line"] += 1
        elif kernel.verdict != checker.verdict:
            fault = "another verdict"
        elif kernel.out != checker.out or (kernel.verdict == "refused" and kernel.err != checker.err):
            fault = "another output"
        count[mutant.kind] += 1
        count[mutant.kind, mutant.rule] += 1
        if fault:
            failed += 1
            print("FAIL %s: %s: kernel %s, checker %s" % (mutant.name, fault, kernel.verdict, checker.verdict))
    return count, failed


def survivors(job):
    index, source = job
    check = weaken.load(source)
    other = None
    for mutant, right in TARGETS:
        if other and (len(mutant.data) > LARGE or mutant.kind == "seed"):
            break
        got = corpus.in_process(check, mutant.data)
        if got.verdict == "accepted" != right.verdict:
            return index, "accepted", mutant.name
        if other is None and (got.verdict != right.verdict or (got.verdict == "refused" and got.err != right.err)):
            other = "%s: %s" % (mutant.name, got.verdict)
    return index, "other" if other else "not caught", other


def main():
    global CHECK, TARGETS
    context = multiprocessing.get_context("fork")
    CHECK = corpus.module(corpus.CHECKER).check
    with ProcessPoolExecutor(corpus.JOBS, mp_context=context) as pool:
        good, bad, unknown = collect(pool)
        if sys.argv[1:2] == ["--show"]:
            sys.stdout.buffer.write(next(mutant.data for mutant in good + bad + unknown if mutant.name == sys.argv[2]))
            return 0
        count, failed = compare(good + bad + unknown, pool)
    for label in seeds.SEEDS:
        if count["values", label] < 100:
            failed += 1
            print("FAIL %s: only %d mutants with values" % (label, count["values", label]))
    print("mutants: right=%d wrong by values=%d wrong by structure=%d stored=%d unknown=%d two faults in one line=%d fail=%d" % (
        count["seed"], count["values"], count["structure"], count["stored"], count["unknown"], count["two faults in one line"], failed))
    order = sorted(bad, key=lambda mutant: (len(mutant.data) > LARGE, mutant.kind != "structure")) + good
    TARGETS = [(mutant, corpus.in_process(CHECK, mutant.data)) for mutant in order]
    sources = list(weaken.variants(corpus.CHECKER))
    result = collections.Counter()
    with ProcessPoolExecutor(corpus.JOBS, mp_context=context) as pool:
        for index, kind, name in pool.map(survivors, [(index, source) for index, (label, source) in enumerate(sources)]):
            result[kind] += 1
            if "--conditions" in sys.argv[1:]:
                print("%s: %s: %s" % (sources[index][0], kind, name))
            if kind == "not caught":
                failed += 1
                print("FAIL condition not caught: " + sources[index][0])
    print("conditions: removed=%d a wrong certificate passes=%d another verdict or list=%d not caught=%d" % (
        len(sources), result["accepted"], result["other"], result["not caught"]))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
