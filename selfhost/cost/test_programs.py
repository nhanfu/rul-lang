import os
import re
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
BUILD = os.path.join(ROOT, "selfhost", "build")
RULC = os.path.join(BUILD, "rulc")
CHECK = os.path.join(ROOT, "selfhost", "crosskernel", "check.py")
GHOST = re.compile(r"math::(min|max|ilog2|pow2)\(")
ERASED = re.compile(r"math::|^use |^\s+cost |\biterations\b", re.M)
UNPROVED = " needs a proved program"


def run(args, data=None):
    return subprocess.run(args, input=data, capture_output=True, text=True)


def cases(listed="cases.txt"):
    with open(os.path.join(HERE, listed)) as f:
        for line in f:
            name, want = line.rstrip("\n").split(" ", 1)
            yield name, want


def source(name):
    with open(os.path.join(HERE, name + ".rux")) as f:
        return f.read()


def erased(text):
    lines = []
    for line in text.split("\n"):
        words = line.split()
        if words and words[0] in ("requires", "ensures", "cost") and (words[0] == "cost" or GHOST.search(line)):
            line = ""
        elif words and words[0] == "while" and "invariant" in line:
            line = re.sub(r"( iterations [^{]*?(?= invariant|\{)| invariant [^{]*(?=\{))", " ", line)
        lines.append(line)
    return "\n".join(lines)


def build(work, name, *flags):
    out = os.path.join(work, name.replace("/", "_") + "".join(flags))
    path = os.path.join(HERE, name + ".rux")
    done = run([RULC, *flags, path, out])
    return done, out


def accepted(work, name, want):
    done, out = build(work, name)
    if done.returncode != 0:
        return ["does not build: " + done.stderr.strip().split("\n")[0]]
    faults = []
    got = int.from_bytes(subprocess.run([out], capture_output=True).stdout, "little")
    if str(got) != want:
        faults.append("result %d, not %s" % (got, want))
    faults += agree(name, 0)
    text = source(name)
    libs = "--lib=" + os.path.dirname(os.path.join(HERE, name))
    plain = [run([os.path.join(BUILD, "rux"), name, "--proved", libs], t).stdout for t in (text, erased(text))]
    images = [subprocess.run([os.path.join(BUILD, "asm")], input=p.encode(), capture_output=True).stdout for p in plain]
    if not images[0] or images[0] != images[1]:
        faults.append("the program without its ghost clauses has other bytes")
    for flag in ("--no-kernel", "--dev", "--shared"):
        done, out = build(work, name, flag)
        if done.returncode == 0 or os.path.exists(out) or UNPROVED not in done.stderr:
            faults.append("%s: exit code %d: %s" % (flag, done.returncode, done.stderr.strip().split("\n")[-1]))
    return faults


def certificate(name):
    text = source(name)
    for flag in ("--oblig", "--oblig-data"):
        done = run([os.path.join(BUILD, "rux"), name, flag, "--lib=" + os.path.dirname(os.path.join(HERE, name))], text)
        if done.returncode == 0:
            return done.stdout
    return None


def agree(name, want):
    text = certificate(name)
    if text is None:
        return []
    kernel = run([os.path.join(BUILD, "oblig")], text).returncode
    other = run([sys.executable, CHECK], text).returncode
    if (kernel == 0) != (want == 0) or (other == 0) != (want == 0):
        return ["the checkers give %d and %d" % (kernel, other)]
    return []


def refused(work, name, want):
    last, out = build(work, name, "--allow-unverified")
    if (last.returncode == 0) != (ERASED.search(source(name)) is None):
        return ["--allow-unverified: exit code %d" % last.returncode]
    done, out = build(work, name)
    if done.returncode == 0 or os.path.exists(out):
        return ["builds"]
    if want not in done.stderr:
        return ["another message: " + done.stderr.strip().split("\n")[0]]
    if want.startswith("error: "):
        return agree(name, 1)
    return []


def export(work, name):
    faults = []
    for flags in (["--shared"], ["--shared", "--allow-unverified"], ["--shared", "--no-kernel"]):
        done, out = build(work, name, *flags)
        if done.returncode == 0 or os.path.exists(out) or UNPROVED not in done.stderr:
            faults.append("%s: exit code %d" % (" ".join(flags), done.returncode))
    return faults


def pending(work, name, want):
    done, out = build(work, name)
    if done.returncode != 0:
        return ["it is refused now: move the row to cases.txt"]
    got = subprocess.run([out], capture_output=True).returncode
    return [] if str(got) == want else ["exit code %d, not %s" % (got, want)]


def drift():
    with open(os.path.join(ROOT, "examples", "employee", "staff", "field.rux")) as f:
        original = f.read()
    copy = source("real/ok_field")
    faults = []
    for name in ("size", "at", "hex", "add", "put"):
        texts = [re.search(r"^fn %s\(.*?^}\n" % name, text, re.M | re.S) for text in (original, copy)]
        if None in texts or texts[0].group(0) != texts[1].group(0):
            faults.append("%s is not the function of examples/employee/staff/field.rux" % name)
    return faults


def main():
    with tempfile.TemporaryDirectory() as work, ThreadPoolExecutor(os.cpu_count()) as pool:
        jobs = [(name, pool.submit(export, work, name)) for name in ("ghost/export_ghost", "clause/export_cost", "loop/export_iterations")]
        for name, want in cases():
            which = accepted if want.isdigit() else refused
            jobs.append((name, pool.submit(which, work, name, want)))
        waiting = [(name, pool.submit(pending, work, name, want)) for name, want in cases(os.path.join("f64", "pending.txt"))]
        for name, job in waiting:
            if not job.result():
                print("still built: %s" % name)
        jobs += waiting + [("real/ok_field", pool.submit(drift))]
        bad = 0
        for name, job in jobs:
            faults = job.result()
            for fault in faults:
                print("FAIL %s: %s" % (name, fault))
            bad += bool(faults)
    print("ghost and cost: programs=%d fail=%d" % (len(jobs), bad))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
