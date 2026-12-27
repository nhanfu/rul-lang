import os
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from report import Report

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tools/editors"))
RUX = ROOT / "rux/build/rux"
report = Report("tokens")
try:
    import tokens
except ImportError as error:
    report.check("tools/editors/tokens.py", False, str(error))
    report.finish()


def lexed(name):
    with open(ROOT / name, "rb") as file:
        run = subprocess.run([RUX, "x.rux", "--tokens"], stdin=file, capture_output=True)
    return name, run.returncode, run.stdout, run.stderr


def dump(source):
    found = tokens.tokenize(source)
    rows = [b"%d %d:%d %s\n" % (t.kind, t.line, t.column, source[t.start:t.end]) for t in found]
    return b"".join(rows)


names = subprocess.run(["git", "ls-files", "-z", "*.rux"], cwd=ROOT, capture_output=True).stdout.decode().split("\0")[:-1]
same, different, refused, other = 0, [], [], []
with ThreadPoolExecutor(os.cpu_count()) as pool:
    for name, code, out, err in pool.map(lexed, names):
        source = (ROOT / name).read_bytes()
        if code:
            (refused if b"asm" in err and any(source[t.start:t.end] == b"asm" for t in tokens.tokenize(source)) else other).append((name, err))
        elif out == dump(source):
            same += 1
        else:
            different.append(name)
report.check(f"equal to rux --tokens on {same} files", same > 2000 and not different, ", ".join(different[:5]))
report.check(f"the {len(refused)} files that rux cannot split hold an asm block", refused and not other, str(other[:3]))
probe = 'let a = "é" x\nlet b = "q\\\nr" y\n'.encode()
run = subprocess.run([RUX, "x.rux", "--tokens"], input=probe, capture_output=True)
report.check("bytes after a wide character and after a string over two lines", run.stdout == dump(probe), run.stdout.decode())
broken = 'let é = $ "open\nfn f'.encode()
kinds = [t.kind for t in tokens.tokenize(broken)]
report.check("broken text still gives tokens", kinds.count(tokens.UNKNOWN) >= 2 and broken[tokens.tokenize(broken)[-2].start:] == b"f", str(kinds))
report.finish()
