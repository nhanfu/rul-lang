import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

from report import Report

ROOT = Path(__file__).resolve().parents[2]
GEN = ROOT / "editors/gen.py"


def check(root):
    run = subprocess.run([sys.executable, GEN, "--check", "--root", root], capture_output=True, text=True)
    return run.returncode, run.stderr


def changed(name, edit):
    with tempfile.TemporaryDirectory() as work:
        for file in ("rux.rux", "asm.rux"):
            target = Path(work) / "selfhost" / file
            target.parent.mkdir(exist_ok=True)
            shutil.copy(ROOT / "selfhost" / file, target)
        path = Path(work) / "selfhost" / name
        old = path.read_text()
        new = edit(old)
        assert new != old
        path.write_text(new)
        return check(work)


def new_keyword(text):
    text = re.sub(r'(?m)^K_S48 = ', 'K_ZZNEW = "zznew"\nK_S48 = ', text, count=1)
    return text.replace(
        "fn rx::parse_inv() -> i64 {\n",
        'fn rx::parse_inv() -> i64 {\n  if rx::kw("K_ZZNEW.off", "K_ZZNEW.len") == 1 { return 0 }\n', 1)


def new_comparer(text):
    return text + '\nfn rx::zzcmp(s: i64) -> i64 {\n  return i64(i64(r_src[s]) == i64(d0["K_S48.off"]))\n}\n'


report = Report("words")
code, text = check(ROOT)
report.check("every word has one group and the generated files are current", code == 0, "\n" + text)
code, text = changed("rux.rux", new_keyword)
report.check("a new keyword is named", code != 0 and "K_ZZNEW ('zznew'" in text, text[:300])
code, text = changed("rux.rux", lambda t: re.sub(r'(?m)^K_REQ = "requires"', 'K_REQ = "needs"', t))
report.check("a changed spelling makes the files stale", code != 0 and "generated.json differs" in text, text[:300])
code, text = changed("rux.rux", lambda t: re.sub(r"\bK_INV\b", "K_INVX", t))
report.check("a constant that is gone is named", code != 0 and "K_INV of the group" in text, text[:300])
code, text = changed("rux.rux", new_comparer)
report.check("a new function that compares words is named", code != 0 and "rx::zzcmp" in text, text[:300])
code, text = changed("asm.rux", lambda t: t.replace(r"\x07\x01\x00\x0aArenaInput", r"\x07\x01\x00\x0aArenaInpux", 1))
report.check("a changed opcode makes the files stale", code != 0 and "generated.json differs" in text, text[:300])
report.finish()
