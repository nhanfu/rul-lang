import os
import shutil
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
LEAN = os.environ.get("LEAN_PROOF", os.path.normpath(os.path.join(HERE, "..", "..", "tools", "lean")))
TRIALS = (
    ("rule R14 without its case fact", "CrossCheckerRules.lean",
     "      (caseFacts case r.place r.store.index).all o.facts.contains &&\n      o.goal", "      o.goal", "agreement theorems", "agreement theorems"),
    ("a loop without the steps of its tests", "CrossCheckerCost.lean",
     "  let each ← polyPlus m.steps [([], 1)] 1\n", "  let each ← polyPlus m.steps [] 1\n", "agreement theorems", "agreement theorems"),
    ("a bound of a loop that rests on a guard", "CrossCheckerCost.lean",
     "if tag = .req ∨ tag = .law then closedHyps F B s rest else none", "closedHyps F B s rest", "agreement theorems", "agreement theorems"),
    ("a lower bound whose iterations may be below 0", "CrossCheckerCost.lean",
     "    let s ← shownClosed F all s B i top\n    let (s, k) ← normal F s (single counter)\n    let left ← polyPlus k top (-1)\n",
     "    let (s, k) ← normal F s (single counter)\n    let left ← polyPlus k top (-1)\n", "agreement theorems", "agreement theorems"),
    ("a law hyp that rests on a later one", "CrossCheckerRules.lean",
     "other.facts.all usable.contains", "true", "agreement theorems", "agreement theorems"),
    ("a theorem with an open proof", "CrossCheckerSound.lean",
     "  exact plain (by simp [h, Rule.scope]) (certified_sound w.val o cert [] [] ok hyps (by simp) (by simp))", "  sorry", "theorems", "theorems"),
)


def copy(folder):
    shutil.copytree(LEAN, folder, symlinks=True, ignore=lambda path, names: [".git"] if path == LEAN else
                    ["packages"] if path == os.path.join(LEAN, ".lake") else [])
    os.symlink(os.path.join(LEAN, ".lake", "packages"), os.path.join(folder, ".lake", "packages"))


def run(trial):
    title, name, old, new, ran, want = trial
    with tempfile.TemporaryDirectory() as folder:
        place = os.path.join(folder, "lean-proof")
        copy(place)
        path = os.path.join(place, "RulSem", name)
        text = open(path, encoding="utf-8").read()
        if text.count(old) != 1:
            raise SystemExit("trials: the text occurs %d times: %s" % (text.count(old), old))
        with open(path, "w", encoding="utf-8") as handle:
            handle.write(text.replace(old, new))
        return subprocess.run(["sh", os.path.join(HERE, "check_lean.sh")], env={**os.environ, "LEAN_PROOF": place, "PARTS": ran},
                              capture_output=True, text=True)


def main():
    failed = 0
    with ThreadPoolExecutor(2) as pool:
        for (title, name, old, new, ran, want), done in zip(TRIALS, pool.map(run, TRIALS)):
            lines = [line for line in done.stdout.split("\n") if line]
            got = " ".join(line[10:] for line in lines if line.startswith("FAIL part "))
            red = done.returncode == 1 and got == want
            failed += not red
            print("%s: %s, parts: %s" % (title, "red" if red else "NOT AS EXPECTED", got))
            shown = [line for line in lines if not line.startswith("FAIL part ")]
            print("\n".join("  " + line[:180] for line in shown[:4] + shown[max(4, len(shown) - 5):]), flush=True)
    print("lean trials: fail=%d" % failed)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
