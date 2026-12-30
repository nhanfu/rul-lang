import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

from report import Report

ROOT = Path(__file__).resolve().parents[3]
GEN = ROOT / "tools/editors/gen.py"


def check(root):
    run = subprocess.run([sys.executable, GEN, "--check", "--root", root], capture_output=True, text=True)
    return run.returncode, run.stderr


# rux.rux and asm.rux with their modules (rux/rx, rux/am: doc/design/module-state.md section 12); a data key is copied
# into each module that names it, so an edit of a key is made in every file of the tool that has it
TREES = {"rux.rux": "rx", "asm.rux": "am"}


def changed(name, edit, main_only=False):
    with tempfile.TemporaryDirectory() as work:
        for file, folder in TREES.items():
            target = Path(work) / "rux" / file
            target.parent.mkdir(exist_ok=True)
            shutil.copy(ROOT / "rux" / file, target)
            shutil.copytree(ROOT / "rux" / folder, Path(work) / "rux" / folder)
        paths = [Path(work) / "rux" / name]
        if not main_only:
            paths += sorted((Path(work) / "rux" / TREES[name]).glob("*.rux"))
        edited = 0
        for path in paths:
            old = path.read_text()
            new = edit(old)
            if new != old:
                path.write_text(new)
                edited += 1
        assert edited
        return check(work)


def new_keyword(text):
    text = re.sub(r'(?m)^K_S48 = ', 'K_ZZNEW = "zznew"\nK_S48 = ', text, count=1)
    return re.sub(r"(?m)^(fn (?:rx::)?parse_inv\([^)]*\) -> i64 \{\n)",
                  r'\1  if rx::kw("K_ZZNEW.off", "K_ZZNEW.len") == 1 { return 0 }\n', text, count=1)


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
code, text = changed("rux.rux", new_comparer, main_only=True)
report.check("a new function that compares words is named", code != 0 and "rx::zzcmp" in text, text[:300])
code, text = changed("asm.rux", lambda t: t.replace(r"\x07\x01\x00\x0aArenaInput", r"\x07\x01\x00\x0aArenaInpux", 1))
report.check("a changed opcode makes the files stale", code != 0 and "generated.json differs" in text, text[:300])
code, text = changed("rux.rux", lambda t: t.replace('|STDIO|TASK|FFI|"', '|STDIO|FFI|TASK|"', 1))
report.check("capability words of the manifest in another order than the capability group are named",
             code != 0 and "K_PK_CAPS" in text, text[:300])
code, text = changed("rux.rux", lambda t: t.replace('|STDIO|TASK|FFI|"', '|STDIO|TASK|"', 1))
report.check("a capability that the manifest does not know is named", code != 0 and "K_PK_CAPS" in text, text[:300])
code, text = changed("rux.rux", lambda t: re.sub(r'(?m)^K_PK_ENV = ', 'K_PK_ZZ = "one|two|"\nK_PK_ENV = ', t, count=1))
report.check("a new word list of the manifest is named", code != 0 and "K_PK_ZZ" in text, text[:300])
report.finish()
