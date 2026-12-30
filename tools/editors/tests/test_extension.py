import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

from report import Report

ROOT = Path(__file__).resolve().parents[3]
report = Report("extension")
code = shutil.which("code")
electron = Path(os.environ.get("CODE_BINARY") or (Path(code).resolve().parents[1] / "code" if code else "no-code-on-PATH"))
if not report.check("VS Code and xvfb-run are installed", electron.is_file() and shutil.which("xvfb-run"), str(electron)):
    report.finish()
with tempfile.TemporaryDirectory(prefix="rux-code-") as work:
    folder = Path(work) / "project"
    (folder / ".vscode").mkdir(parents=True)
    (folder / ".vscode/settings.json").write_text('{ "rux.python": "/bin/false", "rux.home": "/nowhere" }\n')
    shutil.copy(ROOT / "rux/tests/proof/bad_and_index.rux", folder)
    (folder / "a.rul").write_text("cap 0x0\n")
    package, host = Path(work) / "rux.vsix", Path(work) / "host"
    host.mkdir()
    (host / "package.json").write_text(
        '{ "name": "host", "publisher": "local", "version": "0.0.1", "engines": { "vscode": "^1.91.0" } }\n')
    env = {k: v for k, v in os.environ.items() if not k.startswith(("ELECTRON_", "VSCODE_"))}
    env |= {"HOME": work, "RUX_EDITOR_WORK": str(folder), "RUX_EXTENSION": str(ROOT / "tools/editors/vscode")}
    env.pop("RUX_HOME", None)
    places = [f"--user-data-dir={work}/data", f"--extensions-dir={work}/extensions"]
    pack = subprocess.run([sys.executable, ROOT / "tools/editors/vscode/pack.py", package], capture_output=True, text=True)
    report.check("pack.py writes a package", pack.returncode == 0 and package.is_file(), pack.stderr)
    install = subprocess.run(["code", *places, "--install-extension", package], env=env, capture_output=True, text=True)
    report.check("VS Code installs the package", install.returncode == 0, (install.stdout + install.stderr)[-600:])
    command = [
        "xvfb-run", "-a", str(electron), str(folder), "--no-sandbox", "--disable-gpu", "--disable-updates",
        "--skip-welcome", "--skip-release-notes", "--disable-workspace-trust", "--disable-telemetry",
        *places, f"--extensionDevelopmentPath={host}",
        f"--extensionTestsPath={ROOT}/tools/editors/tests/extension_host.cjs",
    ]
    try:
        run = subprocess.run(command, env=env, capture_output=True, text=True, timeout=120)
        output = run.stdout + run.stderr
    except subprocess.TimeoutExpired as error:
        output = f"no end within 120 s {error.stdout} {error.stderr}"
    result = folder / "result"
    if report.check("the test ran inside VS Code", result.exists(), output[-1500:]):
        for line in result.read_text().splitlines():
            print(line)
            report.passed += line.startswith("PASS")
            report.failed += line.startswith("FAIL")
report.finish()
