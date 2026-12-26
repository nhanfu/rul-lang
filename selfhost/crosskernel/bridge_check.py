import collections
import multiprocessing
import os
import re
import subprocess
import sys
import tempfile
from concurrent.futures import ProcessPoolExecutor

import bridge
import corpus

LIST = os.path.join(corpus.HERE, "bridged.txt")
NUMBERS = {"R2": [-1], "R12": [-1], "R3": slice(3, None), "R4": [-1], "R5": [-2, -1], "R11": [3]}
DROPPED = {"requires": "call to ", "ensures": "ensures may not hold", "invariants entry": "loop invariant may not hold on entry",
           "invariants back": "loop invariant may not be preserved", "accesses": "index "}


def split(text):
    head, blocks = [], []
    for line in text.split("\n")[:-1]:
        if line.startswith("obligation "):
            blocks.append([])
        else:
            (blocks[-1] if blocks else head).append(line)
    return head, blocks


def joined(head, blocks):
    result = list(head)
    for number, block in enumerate(blocks, 1):
        result += ["obligation %d" % number] + block
    return "".join(line + "\n" for line in result)


def without_block(blocks, gone):
    result = []
    for index, block in enumerate(blocks):
        if index == gone:
            continue
        words = block[-1].split(" ")
        places = NUMBERS.get(words[1], [])
        places = range(len(words))[places] if isinstance(places, slice) else places
        for place in places:
            number = int(words[place])
            if number == gone + 1:
                return None
            if number > gone + 1:
                words[place] = str(number - 1)
        result.append(block[:-1] + [" ".join(words)])
    return result


def written(source, note):
    return "invariant " + note[len("cannot show "):] in " ".join(source.split())


def broken(source, text):
    head, blocks = split(text)
    for index, line in enumerate(head):
        if line.startswith("store "):
            yield "stores", joined(head[:index] + head[index + 1:], blocks)
        if line.startswith("spec "):
            other = [re.sub(r"-?\d+\Z", lambda found: str(int(found.group()) + 1), item) if item[4:] == line[5:] or item == line else item
                     for item in head]
            yield "spec", joined(other, blocks)
    for index, block in enumerate(blocks):
        what = block[1][len("what "):]
        for name, start in DROPPED.items():
            if what.startswith(start):
                rest = without_block(blocks, index)
                if name.startswith("invariants") and not written(source, block[2][len("note "):]):
                    name = "invariants, not in the source"
                if rest is not None:
                    yield name, joined(head, rest)


def accepted(text):
    data = text.encode("latin-1")
    return corpus.kernel(data).verdict == "accepted" and corpus.in_process(CHECK, data).verdict == "accepted"


def failures(source, text):
    result, count = bridge.bridge(source, text)
    return result, count, [name for name, value in result.items() if value.startswith("FAIL")]


def program(name):
    source = corpus.read(name).decode("latin-1")
    if not bridge.readable(source):
        return name, None
    seen, answers = set(), []
    for mode in corpus.MODES:
        data = corpus.generate(name, mode)
        if data is None or data in seen:
            continue
        seen.add(data)
        text = data.decode("latin-1")
        if not accepted(text):
            continue
        result, count, failed = failures(source, text)
        trial = collections.Counter()
        kept = {}
        for entry, wrong in broken(source, text):
            if entry == "stores" and result["stores"] != "ok" or result[re.split("[ ,]", entry)[0]] != "ok":
                continue
            if not accepted(wrong):
                trial[entry, "the kernels refuse it"] += 1
                continue
            caught = bool(failures(source, wrong)[2])
            if entry == "invariants, not in the source":
                trial[entry, "nothing to compare"] += 1
                continue
            trial[entry, "caught" if caught else "not caught"] += 1
            if not caught:
                kept.setdefault(entry, name + ":" + mode)
        answers.append((mode, result, count, trial, kept))
    return name, answers


TABLE = """cap STDIO
region t: [i64; 8] slot 0
"""
MAIN = """entry fn main() -> i64 {
  return f(%s)
}
"""
TRUSTED = [
    ("goal, and the form of req, ens and inv", TABLE + """fn f(a: i64, b: i64) -> i64
  requires 0 <= a && a < 8
  ensures result == a
{
  var i = 0
  while i < 9 @bound(9) invariant 5 <= i {
    i += 1
  }
  return t[b]
}
""" + MAIN % "9, 99", "", {}),
    ("guard", TABLE + "fn f(b: i64) -> i64 {\n  return t[b]\n}\n" + MAIN % "99", "",
     {"index ": ["hyp guard 1*b ; goal 1*b ; rule R1 1 1", "hyp guard -1*b 7 ; goal -1*b 7 ; rule R1 1 1"]}),
    ("ssa", TABLE + "fn f(b: i64) -> i64 {\n  return t[b]\n}\n" + MAIN % "99", "",
     {"index ": ["hyp ssa 1*b ; goal 1*b ; rule R1 1 1", "hyp ssa -1*b 7 ; goal -1*b 7 ; rule R1 1 1"]}),
    ("mono", TABLE + "fn f(a: i64, b: i64) -> i64\n  requires 0 <= a && a <= 2\n{\n  return t[a * b]\n}\n" + MAIN % "2, 99",
     "mono mono$1$a$a a a",
     {"index ": ["hyp req 1*a ; hyp req -1*a 2 ; goal 1*mono$1$a$a ; rule R16 1 1 0 0 1 1",
                 "hyp req 1*a ; hyp req -1*a 2 ; goal -1*mono$1$a$a 7 ; rule R16 1 2 0 2 1 1"]}),
    ("app", "cap STDIO\nspec fn g(n: i64) -> i64 {\n  if n == 0 {\n    return 5\n  }\n  if n == 1 {\n    return 1\n  }\n  return g(n - 1) + g(n - 2)\n}\n"
     "fn f(n: i64) -> i64\n  requires 0 <= n && n < 9\n  ensures result == g(n)\n{\n  return 1\n}\n" + MAIN % "0",
     "spec g 1 1 0 5 1 ; src g 1 1 0 5 1 ; app x g 1",
     {"ensures ": ["goal 1*x -1 ; rule R9 x 1 0 1", "goal -1*x 1 ; rule R9 x 0 1 1"]}),
    ("cell", TABLE + "fn f(a: i64) -> i64\n  requires t[1] == 3\n{\n  return t[t[0]]\n}\n" + MAIN % "0", "cell c t 0 1",
     {"index ": ["goal 0 ; rule R1 1"] * 2 + ["hyp req 1*c -3 ; goal 1*c ; rule R1 1 1", "hyp req -1*c 3 ; goal -1*c 7 ; rule R1 1 1"] * 2}),
    ("store: the value", TABLE + "fn f(a: i64, b: i64) -> i64\n  requires 0 <= a && a < 8\n{\n  t[a] = b\n  return t[t[a]]\n}\n" + MAIN % "0, 99",
     "cell o t 0 1*a ; cell n t 1 1*a ; store t 0 1 a 3", "stored"),
    ("store: the index", TABLE + "fn f(a: i64, b: i64) -> i64\n  requires 0 <= a && a < 8\n{\n  t[b] = 3\n  return t[t[a]]\n}\n" + MAIN % "0, 7",
     "cell o t 0 1*a ; cell n t 1 1*a ; store t 0 1 a 3", "stored"),
    ("store: a function the bridge does not list", TABLE + "fn f(a: i64) -> i64\n  requires 0 <= a && a < 8\n{\n  if a < 5 {\n    t[a] = 99\n  }\n"
     "  return t[t[a]]\n}\n" + MAIN % "0", "", {}),
    ("rapp", "cap STDIO\nregion t: [i64; 8] slot 0\nregion q: [i64; 8] slot 1\nspec fn total(n: i64) -> i64 {\n  if n == 0 {\n    return 0\n  }\n"
     "  return total(n - 1) + t[n - 1]\n}\nfn f() -> i64\n  ensures result == total(1)\n{\n  return q[0]\n}\n" + MAIN % "",
     "rapp s q 0 1 ; cell c q 0 0", "summed"),
]
STORED = ["goal 1*n -3 ; rule R14 2 0 o n", "goal -1*n 3 ; rule R14 2 1 o n"]
SUMMED = ["goal -1*c 1*s ; rule R15 0 s", "goal 1*c -1*s ; rule R15 1 s"]


def stated(source, head, changes):
    with tempfile.TemporaryDirectory() as folder:
        with open(os.path.join(folder, "p.rux"), "w", encoding="utf-8") as handle:
            handle.write(source)
        done = subprocess.run([corpus.RUX, "p.rux", "--oblig"], input=source.encode(), capture_output=True, cwd=folder)
    if done.returncode:
        raise SystemExit("bridge_check: no obligations: " + done.stderr.decode()[-300:])
    old, blocks = split(done.stdout.decode())
    first = []
    if changes == "stored":
        zero = "hyp guard 0 ; "
        first = [zero + text for text in STORED]
        facts = zero + "hyp cell 1*n -3 ; hyp cell -1*n 3 ; "
        changes = {"index ": ["goal 0 ; rule R1 1"] * 2 + [facts + "goal 1*n ; rule R1 0 1 0 1", facts + "goal -1*n 7 ; rule R1 0 0 1 1"] * 2}
    elif changes == "summed":
        first = SUMMED
        facts = "hyp cell -1*c 1*s ; hyp cell 1*c -1*s ; "
        changes = {"ensures ": [facts + "goal 1*c -1*s ; rule R1 0 1 1", facts + "goal -1*c 1*s ; rule R1 1 0 1"]}
    result = [["at p.rux:1:1", "what w", "note n", "help h"] + text.split(" ; ") for text in first]
    seen = collections.Counter()
    for block in blocks:
        lines = ["goal 0", "rule R1 1"]
        for start, texts in changes.items():
            if block[1].startswith("what " + start):
                if seen[start] < len(texts):
                    lines = texts[seen[start]].split(" ; ")
                seen[start] += 1
        result.append(block[:4] + lines)
    return joined(head.split(" ; ") if head else [], result)


def examples():
    failed = 0
    for entry, source, head, changes in TRUSTED:
        text = stated(source, head, changes)
        ok = accepted(text) and not failures(source, text)[2] and bridge.readable(source)
        print("still trusted, a false certificate that is not caught: %s%s" % (entry, "" if ok else ": FAIL, the example does not show it"))
        if not ok:
            failed += 1
            print(failures(source, text)[0], corpus.kernel(text.encode()), corpus.in_process(CHECK, text.encode()))
    return failed


def main():
    global CHECK
    update = "--update" in sys.argv[1:]
    CHECK = corpus.module(corpus.CHECKER).check
    failed = 0
    count, items, trial = collections.Counter(), collections.Counter(), collections.Counter()
    reasons = collections.Counter()
    with ProcessPoolExecutor(corpus.JOBS, mp_context=multiprocessing.get_context("fork")) as pool:
        for name, answers in pool.map(program, corpus.tracked("*.rux"), chunksize=4):
            if answers is None:
                count["programs not read"] += 1
                continue
            count["programs read"] += 1
            count["programs bridged"] += bool(answers)
            for mode, result, own, tried, kept in answers:
                items += own
                trial += tried
                for entry, value in result.items():
                    count["certificates ok for " + entry] += value == "ok"
                    if value.startswith("not bridged"):
                        reasons[value] += 1
                    if value.startswith("FAIL"):
                        failed += 1
                        print("FAIL %s:%s: %s: %s" % (name, mode, entry, value[5:]))
                if "--kept" in sys.argv[1:]:
                    for entry, place in kept.items():
                        print("KEPT %s %s" % (entry, place))
    for name, value in items.items():
        count["listed " + name] = value
    for (entry, kind), value in trial.items():
        count["left out %s: %s" % (entry, kind)] = value
    for entry in list(DROPPED) + ["stores", "spec"]:
        if not trial[entry, "caught"]:
            failed += 1
            print("FAIL no left out line is caught: " + entry)
    if update:
        with open(LIST, "w", encoding="utf-8") as handle:
            handle.writelines("%d %s\n" % (count[name], name) for name in sorted(count))
    for line in open(LIST, encoding="utf-8"):
        want, name = line.rstrip("\n").split(" ", 1)
        lower = "not caught" not in name and "refuse" not in name and "not read" not in name
        if lower and count[name] < int(want):
            failed += 1
            print("FAIL count: %s %d, stored %s" % (name, count[name], want))
    failed += examples()
    for name in sorted(count):
        print("bridge %s: %d" % (name, count[name]))
    for text, value in reasons.most_common(12):
        print("%s: %d" % (text, value))
    print(bridge.TRUSTED)
    print("bridge: programs=%d of %d fail=%d" % (count["programs bridged"], count["programs read"] + count["programs not read"], failed))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
