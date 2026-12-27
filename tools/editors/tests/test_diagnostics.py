import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from report import Report

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tools/editors/lsp"))
from client import Client

TESTS = ROOT / "rux/tests"
report = Report("diagnostics")
if not (ROOT / "tools/editors/lsp/rux_lsp.py").exists():
    report.check("the error of bad_and_index.rux is published", False, "there is no server: tools/editors/lsp/rux_lsp.py")
    report.finish()

WORK = Path(tempfile.mkdtemp(prefix="rux-editor-test-"))
HOME, TEMP = WORK / "home", WORK / "tmp"
HOME.mkdir()
TEMP.mkdir()
ENV = {"HOME": str(HOME), "TMPDIR": str(TEMP), "RUX_LSP_LOG": str(WORK / "log")}


def place(d):
    start = d["range"]["start"]
    return start["line"] + 1, start["character"] + 1


def write(name, text):
    path = WORK / name
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text)
    return path


def copy(name, source):
    path = WORK / name
    path.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy(ROOT / source, path)
    return path


def reports(text):
    found = set()
    for head, line, column, more in re.findall(r"(?m)^error: (.*)\n  --> .*:(\d+):(\d+)\n((?:   [|=] ?.*\n)*)", text):
        parts = [re.sub(r"^ *[|=] ", "", row) for row in more.splitlines()]
        found.add((int(line), int(column), "\n".join([head, *parts])))
    return found


def processes(marker):
    return subprocess.run(["pgrep", "-f", marker], capture_output=True, text=True).stdout.split()


client = Client(ENV)


def case(name):
    def run(function):
        try:
            good, detail = function()
        except (TimeoutError, EOFError, IndexError) as error:
            good, detail = False, repr(error)
        report.check(name, good, str(detail)[:600])
    return run


@case("the error of bad_and_index.rux has the place, the text and the help of rulc")
def _():
    found = client.check(copy("one/bad_and_index.rux", "rux/tests/proof/bad_and_index.rux"))
    good = len(found) == 1 and place(found[0]) == (9, 18) and found[0]["severity"] == 1
    return good and "help: add a guard" in found[0]["message"], found


@case("the range of the error covers the word i")
def _():
    path = WORK / "one/bad_and_index.rux"
    client.save(path)
    d = client.diagnostics(path)[0]["range"]
    line = path.read_text().splitlines()[d["start"]["line"]]
    return line[d["start"]["character"]:d["end"]["character"]] == "i", d


@case("every bad program of the proof tests gives the reports of its .err file")
def _():
    errors = sorted((TESTS / "proof").glob("bad_*.err"))
    paths = {e: copy(f"proof/{e.stem}.rux", e.with_suffix(".rux").relative_to(ROOT)) for e in errors}
    clients = [client] + [Client(ENV) for _ in range(3)]

    def run(index):
        wrong = []
        for e in errors[index::len(clients)]:
            now = {(*place(d), d["message"]) for d in clients[index].check(paths[e])}
            if now != reports(e.read_text()):
                wrong.append((e.name, sorted(now), sorted(reports(e.read_text()))))
        return wrong
    with ThreadPoolExecutor(len(clients)) as pool:
        wrong = [w for part in pool.map(run, range(len(clients))) for w in part]
    for extra in clients[1:]:
        extra.close()
    return len(errors) > 100 and not wrong, wrong[:2]


@case("an error in a module is published for the file of the module")
def _():
    main = copy("mod/mod_proof_alone.rux", "rux/tests/rux/mod_proof_alone.rux")
    module = copy("mod/mods/bad_proof.rux", "rux/tests/rux/mods/bad_proof.rux")
    found = client.check(main)
    inside = client.diagnostics(module)
    return not found and len(inside) == 1 and place(inside[0]) == (4, 15), (found, inside)


@case("a module that is corrected and saved loses the error that its program found")
def _():
    module = WORK / "mod/mods/bad_proof.rux"
    client.open(module)
    client.change(module, module.read_text().replace("(i: i64) -> i64 {", "(i: Fin 4) -> i64 {"))
    client.save(module)
    return client.diagnostics(module) == [], module.read_text()


@case("a library module without an entry has no error")
def _():
    found = client.check(copy("lib/zig/array_list.rux", "stdlib/zig/array_list.rux"))
    return found == [], found


@case("a wrong module has the error of the kernel")
def _():
    found = client.check(copy("lib/mods/bad_proof.rux", "rux/tests/rux/mods/bad_proof.rux"))
    return len(found) == 1 and place(found[0]) == (4, 15) and "help: " in found[0]["message"], found


@case("a link module is checked without a proof, and the server says so")
def _():
    found = client.check(copy("link/stdlib/base64.rux", "stdlib/base64.rux"))
    return [d["severity"] for d in found] == [3] and "no proof was tried" in found[0]["message"], found


@case("a package file is checked as a package, with the modules of the folder of rux.toml")
def _():
    shutil.copytree(ROOT / "rux/tests/package/package/uses_module", WORK / "pk")
    found = client.check(WORK / "pk/pkgs/greet/greet.rux")
    return found == [], found


@case("an error in a package file is published at its place")
def _():
    path = WORK / "pk/pkgs/greet/greet.rux"
    text = path.read_text()
    client.change(path, text.replace("return sys_write(1, line, 0, 2)", "return xx"))
    client.save(path)
    found = client.diagnostics(path)
    path.write_text(text)
    return len(found) == 1 and place(found[0]) == (10, 10) and found[0]["severity"] == 1, found


@case("a part file is checked through its program, and its error is published for the part")
def _():
    copy("part/part_error_place.rux", "rux/tests/rux/part_error_place.rux")
    part = copy("part/parts/wrong.rux", "rux/tests/rux/parts/wrong.rux")
    found = client.check(part)
    return len(found) == 1 and place(found[0]) == (3, 10) and "xx" in found[0]["message"], found


@case("columns count UTF-16 units after wide characters")
def _():
    text = 'cap auto\n\ndata d { A = "é😀" } const N: zz = 1\n\nentry fn main() -> i64 {\n  return 0\n}\n'
    found = client.check(write("wide/a.rux", text))
    start = text.splitlines()[2].encode("utf-16-le").index(": zz".encode("utf-16-le")) // 2
    d = found[0]["range"]
    return (d["start"], d["end"]) == ({"line": 2, "character": start}, {"line": 2, "character": start + 1}), found


@case("a corrected program has an empty list")
def _():
    path = write("fix/a.rux", "entry fn main() -> i64 {\n  return xx\n}\n")
    before = client.check(path)
    client.change(path, "entry fn main() -> i64 {\n  return 0\n}\n")
    client.save(path)
    after = client.diagnostics(path)
    return len(before) == 1 and place(before[0]) == (2, 10) and after == [], (before, after)


@case("a warning is a warning")
def _():
    found = client.check(write("warn/a.rux", "cap STDIO | NET\n\nentry fn main() -> i64 {\n  return 0\n}\n"))
    return len(found) == 1 and found[0]["severity"] == 2 and place(found[0])[0] == 1, found


@case("a program outside the proof has one error with NOT VERIFIED, at the place of the reason")
def _():
    text = "cap STDIO\n\nentry fn main() -> i64 {\n  switch sys_argc() {\n    0 => { sys_exit(3) }\n    2 => { sys_exit(4) }\n  }\n  return 0\n}\n"
    found = client.check(write("gap/gap.rux", text))
    return len(found) == 1 and "NOT VERIFIED" in found[0]["message"] and found[0]["severity"] == 1 and place(found[0]) == (4, 3), found


@case("a Rul file with an unknown directive on line 2")
def _():
    found = client.check(write("rul/a.rul", "cap 0x0\nFoo 1\n"))
    return len(found) == 1 and place(found[0]) == (2, 1) and "unknown directive 'Foo'" in found[0]["message"], found


@case("a verifier error of a Rul file is on the line of its node")
def _():
    path = write("rul/b.rul", "# one line more\n" + (ROOT / "rux/golden/cli/fixtures/badffi.rul").read_text())
    line = next(i for i, row in enumerate(path.read_text().splitlines(), 1) if "FfiCall" in row)
    found = client.check(path)
    return len(found) == 1 and place(found[0]) == (line, 1) and "InvalidFfiUse" in found[0]["message"], (line, found)


@case("a Rul module is checked as a module")
def _():
    found = client.check(copy("rul/app.rul", "rux/golden/cli/fixtures/app.rul"))
    return found == [], found


def fake(name, script):
    root = WORK / name
    for part in ("tools/editors", "rux"):
        (root / part).mkdir(parents=True)
    build = root / "rux/build"
    build.mkdir()
    for tool in ("rux", "asm", "oblig", "rul"):
        os.symlink(ROOT / "rux/build" / tool, build / tool)
    write(f"{name}/rux/build/rulc", script).chmod(0o755)
    return {**ENV, "RUX_HOME": str(root)}


@case("a run over the time limit is stopped with all its processes, and a warning says so")
def _():
    env = fake("slow", "#!/bin/sh\nsleep 7301 &\n(sleep 7302; echo no) &\nmktemp > /dev/null\nsleep 7303\n")
    slow = Client({**env, "RUX_LSP_TIMEOUT": "1"})
    found = slow.check(WORK / "fix/a.rux", 10)
    left = processes("^sleep 730[123]$")
    slow.close()
    return len(found) == 1 and found[0]["severity"] == 2 and "did not finish" in found[0]["message"] and not left, (found, left)


@case("of two quick saves only the second gives a result, and a stop ends the running check")
def _():
    env = fake("count", '#!/bin/sh\nfor f; do last=$file; file=$f; done\nif grep -q first "$last"; then sleep 7311; fi\necho "$last:1:1: $(cat "$last")" >&2\nexit 1\n')
    quick = Client(env)
    path = write("quick/a.rux", "entry fn first")
    quick.open(path)
    quick.save(path)
    time.sleep(0.3)
    quick.change(path, "entry fn second")
    quick.save(path)
    found = quick.diagnostics(path, 10)
    time.sleep(0.3)
    more = [m for m in list(quick.inbox.queue) if m]
    left = processes("^sleep 7311$")
    write("quick/a.rux", "entry fn first")
    quick.save(path)
    time.sleep(0.3)
    running = processes("^sleep 7311$")
    code = quick.close()
    end = processes("^sleep 7311$")
    good = [d["message"] for d in found] == ["entry fn second"] and not more and not left and running and not end and code == 0
    return good, (found, more, left, running, end, code)


@case("a server that is terminated stops the running check")
def _():
    path = WORK / "quick/a.rux"
    cut = Client({**ENV, "RUX_HOME": str(WORK / "count")})
    cut.open(path)
    cut.save(path)
    time.sleep(0.4)
    running = processes("^sleep 7311$")
    cut.process.terminate()
    cut.process.wait(10)
    return running and not processes("^sleep 7311$"), running


@case("a line of an unknown form is shown on line 1")
def _():
    odd = Client(fake("odd", "#!/bin/sh\necho 'something new' >&2\nexit 1\n"))
    found = odd.check(WORK / "fix/a.rux", 10)
    odd.close()
    return [(place(d), d["message"], d["severity"]) for d in found] == [((1, 1), "something new", 1)], found


@case("a failure without a message is not silence")
def _():
    mute = Client(fake("mute", "#!/bin/sh\nexit 3\n"))
    found = mute.check(WORK / "fix/a.rux", 10)
    mute.close()
    return len(found) == 1 and found[0]["severity"] == 1 and "3" in found[0]["message"], found


@case("without a build one message names the command that builds it")
def _():
    (WORK / "empty/rux").mkdir(parents=True)
    none = Client({**ENV, "RUX_HOME": str(WORK / "empty")})
    none.open(WORK / "fix/a.rux")
    none.save(WORK / "fix/a.rux")
    none.save(WORK / "fix/a.rux")
    shown = none.wait(lambda m: m.get("method") == "window/showMessage", 10)["params"]["message"]
    time.sleep(0.3)
    again = [m for m in list(none.inbox.queue) + none.seen if m and m.get("method") == "window/showMessage"]
    none.close()
    return "sh rux/bootstrap.sh" in shown and not again, (shown, again)


@case("a build older than the compiler sources gives one message")
def _():
    env = fake("old", "#!/bin/sh\nexit 0\n")
    write("old/rux/rux.rux", "")
    os.utime(WORK / "old/rux/rux.rux", (time.time() + 1000,) * 2)
    old = Client(env)
    found = old.check(WORK / "fix/a.rux", 10)
    shown = old.wait(lambda m: m.get("method") == "window/showMessage", 10)["params"]["message"]
    old.close()
    return "older" in shown and "sh rux/bootstrap.sh" in shown and found == [], shown


@case("the employee program is clean within 10 s")
def _():
    folder = WORK / "examples/employee"
    shutil.copytree(ROOT / "examples/employee", folder)
    start = time.monotonic()
    found = client.check(folder / "employee.rux")
    spent = time.monotonic() - start
    print(f"     the check took {spent:.2f} s")
    return found == [] and spent < 10, (spent, found)


@case("a compiler source is checked as rulc builds it, without the kernel")
def _():
    found = client.check(ROOT / "rux/rl_reader.rux")
    return found == [], found


@case("an unknown request gets an error, and an unknown file is not checked")
def _():
    answer = client.request("textDocument/hover", {})
    client.save(WORK / "notes.txt")
    return answer["error"]["code"] == -32601, answer


@case("the server ends with code 0 and leaves no file in the cache or the temporary directory")
def _():
    code = client.close()
    left = [str(p) for d in (HOME, TEMP) for p in d.rglob("*")]
    return code == 0 and not left, (code, left[:5])


log = WORK / "log"
trace = log.read_text() if log.exists() else ""
report.check("the server has no internal error", "Traceback" not in trace, trace[-800:])
shutil.rmtree(WORK)
report.finish()
