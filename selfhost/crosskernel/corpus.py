import collections
import hashlib
import importlib.util
import os
import re
import subprocess
import sys

sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
SPEC = os.path.join(ROOT, "selfhost", "design", "oblig-format.md")
BUILD = os.environ.get("BUILD", os.path.join(ROOT, "selfhost", "build"))
KERNEL = os.environ.get("KERNEL", os.path.join(BUILD, "oblig"))
CHECKER = os.environ.get("CHECKER", os.path.join(HERE, "check.py"))
RUX = os.environ.get("RUX", os.path.join(BUILD, "rux"))
JOBS = int(os.environ.get("JOBS", os.cpu_count() or 1))

LIMIT_TEXT = re.compile(r"oblig: (input is larger|line \d+: (number out of range|more than|the sum of rule R16 has more than))")

Result = collections.namedtuple("Result", "verdict out err")


def tracked(pattern):
    names = subprocess.run(["git", "ls-files", "-z", pattern, ":(exclude)lean"], cwd=ROOT, capture_output=True, check=True).stdout
    return sorted(name.decode() for name in names.split(b"\0") if name)


def read(name):
    with open(os.path.join(ROOT, name), "rb") as handle:
        return handle.read()


def kernel_verdict(code, out, err):
    text = err.decode("latin-1")
    if code == 0 and not err and re.search(rb"(^|\n)proved \d+\n$", out):
        return "accepted"
    if code == 1 and not out:
        if LIMIT_TEXT.match(text):
            return "limit"
        if text.startswith("oblig: line "):
            return "malformed"
        if text.startswith("error: "):
            return "refused"
    return "exit%d" % code


def kernel(data, *arguments):
    done = subprocess.run([KERNEL, *arguments], input=data, capture_output=True)
    return Result(kernel_verdict(done.returncode, done.stdout, done.stderr), done.stdout, done.stderr)


VERDICTS = {0: "accepted", 11: "refused", 12: "malformed", 13: "limit", 14: "unsupported"}


def checker(data, *arguments):
    done = subprocess.run(["python3", "-I", CHECKER, *arguments], input=data, capture_output=True)
    verdict = VERDICTS.get(done.returncode, "exit%d" % done.returncode)
    return Result(verdict, done.stdout, done.stderr)


def examples():
    fence = None
    lines = []
    number = 0
    for position, line in enumerate(open(SPEC, encoding="utf-8"), 1):
        line = line.rstrip("\n")
        if line.startswith("```"):
            if fence is not None:
                if fence:
                    number += 1
                    yield "example-%02d-line-%d" % (number, start), fence, expand(lines)
                fence = None
            else:
                word = line[3:]
                fence = word if word in ("accepted", "refused", "malformed") else ""
                lines = []
                start = position
        elif fence:
            lines.append(line)


def expand(lines):
    result = []
    for line in lines:
        for part in line.split(" ; "):
            result.append(part)
            if part.startswith("obligation "):
                result += ["at a", "what w", "note n", "help h"]
    return "".join(part + "\n" for part in result).encode()


def rules(data):
    return sorted({line.split(b" ")[1].decode("latin-1") for line in data.split(b"\n") if line.startswith(b"rule ")})


MODES = ("--oblig", "--oblig-jumps", "--oblig-data")
LIBS = ["--lib=" + os.path.join(ROOT, name) for name in ("stdlib", "selfhost/rux", "")]
MERGE = os.path.join(ROOT, "selfhost", "proof", "merge_use.sh")
MATH = os.path.join(ROOT, "packages", "math")
USE = re.compile(rb"^use ([A-Za-z_][A-Za-z0-9_]*)$", re.M)


def merged(data, names):
    return subprocess.run(["sh", MERGE, MATH, *names], input=data, capture_output=True)


def generate(name, mode):
    source = read(name)
    folder, base = os.path.split(os.path.join(ROOT, name))
    done = subprocess.run([RUX, base, mode, *LIBS], input=source, capture_output=True, cwd=folder)
    if done.returncode:
        return None
    uses = [use.decode() for use in USE.findall(source)]
    if uses:
        done = merged(done.stdout, uses)
        if done.returncode:
            return None
    return done.stdout


def awk_file(name):
    done = subprocess.run(["awk", "-f", os.path.join(ROOT, name)], capture_output=True, check=True, env={**os.environ, "LC_ALL": "C"})
    return done.stdout


def merge_case(name):
    uses = read(name[:-len(".oblig")] + ".use").decode().split()
    done = merged(read(name), uses)
    return None if done.returncode else done.stdout


def digest(data):
    return hashlib.sha256(data).hexdigest()


def module(path, name="checker_module"):
    spec = importlib.util.spec_from_file_location(name, path)
    value = importlib.util.module_from_spec(spec)
    sys.dont_write_bytecode = True
    spec.loader.exec_module(value)
    return value


def in_process(check, data, only_print=False):
    try:
        verdict, out, err = check(data, only_print)[:3]
    except Exception as fault:
        return Result("crash", b"", repr(fault).encode())
    return Result(verdict, out.encode("latin-1"), err.encode("latin-1"))
