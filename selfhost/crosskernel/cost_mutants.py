import os
import random
import subprocess
from concurrent.futures import ThreadPoolExecutor

import corpus
import mutate
import test_extension

SEED = 20261227
MUTANTS = 6000
PROGRAMS = 400
FOLDER = os.path.join(corpus.ROOT, "selfhost", "cost")
TAGS = ("req", "inv", "guard", "ssa", "cell", "ens", "law")
KINDS = ("zero", "one", "self", "seq", "alt", "loop", "iter", "call")
LAWS = ("min_eq_left", "min_eq_right", "ilog2_nonneg", "pow2_ilog2_le", "lt_pow2_ilog2", "ilog2_pow2")
NUMBERS = ("0", "1", "2", "3", "4096", "4097", "16777216", "16777217", "-1", "01")
WANTED = ("cost ", "part ", "total ", "ilog2 ", "min ", "rule R17 ", "hyp law ", "hyp req ", "goal ", "mono ")
STATED = "obligation 1 ; goal 0 ; rule R1 1"


def program(seed):
    maker = corpus.module(os.path.join(FOLDER, "random_cost.py"), "random_cost")
    return maker.program(random.Random(seed), -(seed % 3 == 0)).encode()


def certificate(seed):
    done = subprocess.run([corpus.RUX, "f.rux", "--oblig"], input=program(seed), capture_output=True)
    return "random-cost:%d" % seed, None if done.returncode else done.stdout


def changed_word(word, source, names):
    if "*" in word:
        return source.choice(mutate.change_lin([word], source, names))
    if word.lstrip("-").isdigit():
        return source.choice(NUMBERS) if source.random() < 0.3 else mutate.change_number(word, source)
    for group in (TAGS, KINDS, LAWS):
        if word in group:
            return source.choice(group)
    return source.choice(names)


def changed_line(line, source, names):
    words = line.split(" ")
    choice = source.random()
    if choice < 0.06:
        del words[source.randrange(len(words))]
    elif choice < 0.12:
        words.insert(source.randrange(1, len(words) + 1), source.choice(names + ["|", "1", "0", "", "1*" + names[0]]))
    elif choice < 0.55 and any("*" in word for word in words):
        starts = [index for index, word in enumerate(words) if word == "|"] or [words.index("goal") if "goal" in words else 1]
        start = source.choice(starts) + 1
        stop = next((index for index in range(start, len(words)) if words[index] == "|"), len(words))
        try:
            words[start:stop] = mutate.change_lin(words[start:stop], source, names)
        except (ValueError, IndexError):
            return None
    else:
        place = source.randrange(1, len(words))
        words[place] = changed_word(words[place], source, names)
    return " ".join(words)


def changed(text, source):
    lines = text.split("\n")[:-1]
    names = sorted(set(mutate.names_in(lines)) | {word for line in lines if line.startswith("cost ") for word in line.split(" | ")[0].split(" ")[3:]})
    starts = source.choice([start for start in WANTED if any(line.startswith(start) for line in lines)])
    place = source.choice([index for index, line in enumerate(lines) if line.startswith(starts)])
    choice = source.random()
    if choice < 0.04:
        del lines[place]
    elif choice < 0.08:
        lines.insert(source.randrange(len(lines) + 1), lines[place])
    elif choice < 0.12:
        other = source.choice([max(place - 1, 0), min(place + 1, len(lines) - 1)])
        lines[place], lines[other] = lines[other], lines[place]
    else:
        line = changed_line(lines[place], source, names)
        if line is None or line == lines[place]:
            return None
        lines[place] = line
    return "".join(line + "\n" for line in lines)


def edges():
    def block(name, parameters, clause, parts, total, extra=()):
        lines = ["cost %s %s| %s" % (name, "0 " + "".join(word + " " for word in parameters), clause)]
        return lines + ["part %d %s" % (number, part) for number, part in enumerate(parts, 1)] + ["total %d 1" % total, *extra]

    def file(*blocks, before=(), obligations=STATED):
        lines = list(before) + obligations.split(" ; ") + [line for block in blocks for line in block]
        return corpus.expand(lines)

    for count in (1024, 1025):
        yield "blocks-%d" % count, file(*[block("f%d" % index, (), "1", ["one"], 1) for index in range(count)])
    for count in (512, 513):
        lower = [[line.replace("cost f%d 0 " % index, "cost min f%d " % index) for line in block("f%d" % index, (), "1", ["one"], 1)] for index in range(count)]
        yield "both-kinds-%d" % count, file(*lower, *[block("f%d" % index, (), "1", ["one"], 1) for index in range(512)])
    for count in (8191, 8193):
        parts = ["one"] + [part for index in range(1, count - 1, 2) for part in ("one", "seq %d %d" % (index, index + 1))]
        yield "parts-%d" % count, file(block("f", (), str((count + 1) // 2), parts, count))
    for count in (32767, 32768):
        yield "places-%d" % count, file(block("f", ["p%d" % index for index in range(count)], "1", ["one"], 1))
    for depth in (4096, 4097):
        lines = block("f", (), "1", ["zero"], 1)
        yield "depth-%d" % depth, file([lines[0].replace(" 0 ", " %d " % depth)] + lines[1:], obligations="obligation 1 ; goal 1 ; rule R1 1")
    for degree in (4, 8, 9, 16):
        names = ["a"]
        monos = []
        while len(names) < degree:
            left = names[-1]
            monos.append("mono$%d$%s$a" % (len(left), left))
            names.append(monos[-1])
        before = ["mono %s %s a" % (name, names[index]) for index, name in enumerate(monos)]
        yield "degree-%d" % degree, file(block("f", ("a",), "1*%s" % names[-1], ["zero"], 1), before=before,
                                         obligations="obligation 1 ; hyp req 1*%s ; goal 1*%s ; rule R1 1 1" % (names[-1], names[-1]))
    for width in (7, 8, 9):
        letters = ["x%d" % index for index in range(width)]
        before = ["min m %s 1 | %s" % (" ".join("1*" + name for name in letters), " ".join("2*" + name for name in letters)),
                  "min k %s 2 | %s" % (" ".join("1*" + name for name in letters), " ".join("3*" + name for name in letters)),
                  "mono mono$1$k$m k m"]
        yield "width-%d" % width, file(block("f", letters, "1*mono$1$k$m", ["zero"], 1), before=before,
                                       obligations="obligation 1 ; hyp req 1*mono$1$k$m ; goal 1*mono$1$k$m ; rule R1 1 1")
    for terms in (7, 8):
        letters = ["x%d" % index for index in range(terms)]
        products = ["mono$2$%s$%s" % (left, right) for left in letters for right in letters if left <= right]
        clause = "%s 1" % " ".join("1*" + name for name in letters)
        parts = ["zero", "iter 1 k 2 3 | %s" % clause, "iter 2 q 2 4 | %s" % clause]
        given = STATED + " ; obligation 2 ; hyp req %s ; goal %s ; rule R1 1 1" % (clause, clause)
        for number, counter in ((3, "k"), (4, "q")):
            left = "-1*%s %s" % (counter, " ".join("1*" + name for name in letters))
            given += " ; obligation %d ; hyp guard %s ; goal %s ; rule R1 1 1" % (number, left, left)
        before = ["mono %s %s" % (name, " ".join(name.split("$")[2:])) for name in products]
        yield "products-%d" % terms, file(block("f", letters, "1", parts, 3), before=before if len(before) <= 64 else (), obligations=given)
    for count in (64, 65):
        yield "ghosts-%d" % count, corpus.expand(["ilog2 l%d 1*n" % index for index in range(count)] + STATED.split(" ; "))
    for count in (12, 63):
        ladder = ["min m0 1*a | 1*b"] + ["min m%d 1*m%d | 1*a 1*m%d" % (index, index - 1, index - 1) for index in range(1, count)]
        yield "ladder-%d" % count, file(block("f", ("a", "b"), "1*m%d" % (count - 1), ["zero"], 1), before=ladder,
                                        obligations="obligation 1 ; hyp req 1*m%d ; goal 1*m%d ; rule R1 1 1" % (count - 1, count - 1))
    for steps in (4096, 4097):
        yield "coefficient-%d" % steps, file(block("f", (), "1", ["zero", "loop 1 4095", "loop 2 %d" % steps], 3))


def cases(threads):
    programs = corpus.module(os.path.join(FOLDER, "test_programs.py"), "test_programs")
    names = [name for name, want in programs.cases()]
    for name, text in zip(names, threads.map(programs.certificate, names)):
        if text is not None:
            yield "cost cases", "cost-case:" + name, text.encode()


def collect(pool):
    with ThreadPoolExecutor(corpus.JOBS) as threads:
        yield from cases(threads)
    good = []
    for name, verdict, data in test_extension.examples():
        yield "cost examples", "cost-example:" + name, data
        if verdict == "accepted":
            good.append(data.decode("latin-1"))
    for name, data in edges():
        yield "cost edges", "cost-edge:" + name, data
    for name, data in pool.map(certificate, range(PROGRAMS), chunksize=8):
        if data is not None:
            yield "cost programs", name, data
            if len(data) < 20000:
                good.append(data.decode("latin-1"))
    source = random.Random(SEED)
    made = 0
    while made < MUTANTS:
        text = changed(source.choice(good), source)
        if text is not None:
            made += 1
            yield "cost mutants", "cost-mutant:%d" % made, text.encode("latin-1")
