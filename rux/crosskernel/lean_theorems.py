import os
import re
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
LEAN = os.environ.get("LEAN_PROOF", os.path.normpath(os.path.join(HERE, "..", "..", "tools", "lean")))
LIST = os.path.join(HERE, "lean_theorems.txt")
SOURCES = os.path.join(LEAN, "RulSem")
MODULE = "RulSem.CrossCheckerTheorems"
ALLOWED = {"propext", "Classical.choice", "Quot.sound"}
WORDS = re.compile(r"\b(sorry|admit|axiom|native_decide|unsafe|implemented_by|extern|partial|opaque|csimp|skipKernelTC)\b")
ENTRY = re.compile(r"'RulSem\.CrossChecker\.Theorems\.(\w+)' (?:depends on axioms: \[([^\]]*)\]|does not depend on any axioms)")


def words():
    found = []
    for name in sorted(os.listdir(SOURCES)):
        if not re.fullmatch(r"CrossChecker\w*\.lean", name):
            continue
        for number, line in enumerate(open(os.path.join(SOURCES, name), encoding="utf-8"), 1):
            for word in WORDS.findall(line):
                if (name, line.strip()) != ("CrossCheckerMain.lean", "partial def readAll (input : IO.FS.Stream) (data : ByteArray) : IO ByteArray := do"):
                    found.append("%s:%d: %s" % (name, number, word))
    return found


def main():
    failed = 0
    for text in words():
        failed += 1
        print("FAIL word " + text)
    built = subprocess.run(["lake", "build", MODULE], cwd=LEAN, capture_output=True, text=True)
    if built.returncode:
        lines = [line for line in built.stdout.split("\n") if line.startswith("error")]
        print("FAIL the theorems do not build\n" + "\n".join("  " + line[:200] for line in lines[:4]))
        print("lean theorems: fail=%d" % (failed + 1))
        return 1
    source = open(os.path.join(SOURCES, "CrossCheckerTheorems.lean"), encoding="utf-8").read()
    names = re.findall(r"^theorem (\w+)", source, re.M)
    with tempfile.TemporaryDirectory() as folder:
        path = os.path.join(folder, "Axioms.lean")
        with open(path, "w", encoding="utf-8") as handle:
            handle.write("import %s\n" % MODULE + "".join("#print axioms RulSem.CrossChecker.Theorems.%s\n" % name for name in names))
        done = subprocess.run(["lake", "env", "lean", path], cwd=LEAN, capture_output=True, text=True)
    found = {name: sorted(axioms.replace(",", " ").split()) for name, axioms in ENTRY.findall(done.stdout)}
    for name in names:
        if name not in found:
            failed += 1
            print("FAIL no axioms printed for " + name)
        elif set(found[name]) - ALLOWED:
            failed += 1
            print("FAIL %s uses %s" % (name, " ".join(sorted(set(found[name]) - ALLOWED))))
    lines = ["%s %s\n" % (name, " ".join(found.get(name, [])) or "none") for name in names]
    if "--update" in sys.argv[1:]:
        with open(LIST, "w", encoding="utf-8") as handle:
            handle.writelines(lines)
    elif not os.path.exists(LIST) or open(LIST, encoding="utf-8").readlines() != lines:
        failed += 1
        print("FAIL the theorems and their axioms are not the ones of lean_theorems.txt")
    print("lean theorems: named=%d axioms=%s fail=%d" % (len(names), ",".join(sorted(set().union(*found.values()))) or "none", failed))
    return 1 if failed or not names else 0


if __name__ == "__main__":
    sys.exit(main())
