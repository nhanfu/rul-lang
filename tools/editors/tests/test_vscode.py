import json
import re
from pathlib import Path

from report import Report

FOLDER = Path(__file__).resolve().parents[1] / "vscode"
report = Report("vscode")
file = FOLDER / "package.json"
if not report.check("tools/editors/vscode/package.json exists", file.exists()):
    report.finish()
package = json.loads(file.read_text())
gives = package["contributes"]
paths = [x["configuration"] for x in gives["languages"]] + [x["path"] for x in gives["grammars"]]
paths += [package["main"]] if "main" in package else []
missing = [p for p in paths if not (FOLDER / p).exists()]
report.check("every path in package.json exists", len(paths) >= 4 and not missing, str(missing))
report.check("the extensions are .rux and .rul", [x["extensions"] for x in gives["languages"]] == [[".rux"], [".rul"]])
report.check("every language has a grammar", {g["language"] for g in gives["grammars"]} == {x["id"] for x in gives["languages"]})
signs = [json.loads((FOLDER / x["configuration"]).read_text())["comments"]["lineComment"] for x in gives["languages"]]
report.check("the comment sign is #", signs == ["#", "#"], str(signs))
report.check("the extension cannot be published by accident", package.get("private") is True)
for folder in (FOLDER, FOLDER.parent / "tests"):
    names = json.loads((folder / "package.json").read_text())
    wanted = {**names.get("dependencies", {}), **names.get("devDependencies", {})}
    loose = [n for n, v in wanted.items() if not re.fullmatch(r"\d+\.\d+\.\d+", v)]
    report.check(f"npm versions of {folder.name} are exact", not loose, str(loose))
    if wanted:
        lock = json.loads((folder / "package-lock.json").read_text())["packages"]
        open_ = [n for n, v in lock.items() if n and "integrity" not in v]
        report.check(f"npm packages of {folder.name} have checksums", not open_, str(open_))
report.finish()
