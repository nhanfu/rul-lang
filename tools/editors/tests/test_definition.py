"""E3 and E4 of doc/design/tooling-plan.md: hover and go to definition."""
import os
import re
import shutil
import statistics
import subprocess
import sys
import tempfile
import time
from pathlib import Path

from report import Report

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tools/editors/lsp"))
sys.path.insert(0, str(ROOT / "tools/editors"))
from client import Client
import index as names

report = Report("definition")
WORK = Path(tempfile.mkdtemp(prefix="rux-editor-test-"))
client = Client({"HOME": str(WORK), "TMPDIR": str(WORK)})


def case(name):
    def run(function):
        try:
            good, detail = function()
        except (TimeoutError, EOFError, IndexError, KeyError, TypeError) as error:
            good, detail = False, repr(error)
        report.check(name, good, str(detail)[:600])
    return run


def at(path, needle, offset=0, line_has=None):
    """the LSP position of `needle` + offset in the file, on the first line that has it (and line_has)"""
    for n, line in enumerate(path.read_text().split("\n")):
        if needle in line and (line_has is None or line_has in line):
            return {"textDocument": {"uri": path.as_uri()},
                    "position": {"line": n, "character": line.index(needle) + offset}}
    raise IndexError("no %r in %s" % (needle, path))


def ask(method, params):
    return client.request("textDocument/" + method, params).get("result")


def definition(params):
    found = ask("definition", params)
    if not found:
        return None
    path = Path(found["uri"][len("file://"):])
    line = found["range"]["start"]["line"]
    return "%s:%s" % (path.relative_to(ROOT if ROOT in path.parents else WORK), path.read_text().split("\n")[line].strip())


main = WORK / "main.rux"
main.write_text('''# a table
struct Point { x: i64, y: i64 }
enum Colour { Red, Green }
const LIMIT = 10

# get(i): the element at i
fn get(i: i64) -> i64
  requires 0 <= i && i < 4
  ensures result >= 0
  cost 6
{
  return i
}

entry fn main() -> i64 {
  let p: Point = Point { x: 1, y: 2 }
  var total = 0
  'outer: for k in 0..4 {
    let v = get(k)
    total = total + v + p.y + LIMIT
    break 'outer
  }
  let c = Colour.Green
  switch c {
    Colour.Red => { total = 0 }
    Colour.Green => { }
  }
  let r = res_open_at(0, 0, 0, 0, 0, 0)
  switch r {
    SysResult.Ok(fd) => { total = fd }
    SysResult.Err(e) => { total = e }
  }
  return total +
''')
client.open(main)


@case("hover on a call gives the signature, the contract and the comment")
def _():
    got = ask("hover", at(main, "get(k)"))["contents"]["value"]
    want = "```rux\nfn get(i: i64) -> i64\n  requires 0 <= i && i < 4\n  ensures result >= 0\n  cost 6\n```\n\nget(i): the element at i"
    return got == want, got


@case("definition of the locals, the parameter, the for variable, the arm binding and the label")
def _():
    want = {("total", "total = total"): "var total = 0", ("v +", None): "let v = get(k)",
            ("k)", "get(k)"): "'outer: for k in 0..4 {", ("fd }", "total = fd"): "SysResult.Ok(fd) => { total = fd }",
            ("'outer", "break"): "'outer: for k in 0..4 {", ("i\n", None): None}
    bad = []
    for (needle, line_has), line in want.items():
        if line is None:
            continue
        got = definition(at(main, needle, 0, line_has))
        if got != "main.rux:" + line:
            bad.append((needle, got))
    got = definition(at(main, "return i", 7))
    if got != "main.rux:fn get(i: i64) -> i64":
        bad.append(("parameter", got))
    return not bad, bad


@case("definition of items, fields and members")
def _():
    want = {("p.y", 2): "struct Point { x: i64, y: i64 }", ("LIMIT", 0): "const LIMIT = 10",
            ("Colour.Green\n", 0): None, ("Point =", 0): "struct Point { x: i64, y: i64 }",
            ("Green =>", 0): "enum Colour { Red, Green }"}
    bad = []
    for (needle, offset), line in want.items():
        if line is None:
            continue
        got = definition(at(main, needle, offset))
        if got != "main.rux:" + line:
            bad.append((needle, got))
    return not bad, bad


@case("a built-in word has a hover and no definition")
def _():
    got = ask("hover", at(main, "res_open_at"))
    return got is not None and "built-in" in got["contents"]["value"] and ask("definition", at(main, "res_open_at")) is None, got


used = ROOT / "rux/tests/rux/mod_use_basic.rux"
client.open(used)


@case("a qualified name goes to its module")
def _():
    got = definition(at(used, "arith::double", 7))
    return got is not None and got.startswith("rux/tests/rux/mods/arith.rux:") and "fn double" in got, got


@case("the path of a use goes to the first line of the file")
def _():
    got = definition(at(used, "mods.arith", 5))
    return got is not None and got.startswith("rux/tests/rux/mods/arith.rux:"), got


@case("two modules with one name each go to their own file")
def _():
    path = ROOT / "rux/tests/rux/mod_qualified_two.rux"
    client.open(path)
    files = set()
    for line in path.read_text().split("\n"):
        for match in re.finditer(r"\b(\w+)::(\w+)\(", line):
            got = definition(at(path, match.group(0)[:-1], len(match.group(1)) + 2))
            if got:
                files.add(got.split(":")[0])
    return len(files) >= 2, files


@case("for every program with a use, the files that the server finds are those of rux --units")
def _():
    compiler = ROOT / "rux/build/rux"
    if not compiler.exists():
        return False, "no rux/build/rux: run rux/bootstrap.sh"
    bad, programs = [], 0
    for path in sorted((ROOT / "rux/tests/rux").glob("*.rux")):
        text = path.read_bytes()
        if not re.search(rb"(?m)^use ", text):
            continue
        run = subprocess.run([compiler, "--units", str(path)], input=text, capture_output=True,
                             cwd=ROOT / "rux/tests/rux")
        if run.returncode != 0:
            continue
        programs += 1
        program = names.Program(names.Index, [ROOT / "stdlib", ROOT / "rux/rux", ROOT])
        root = names.Index(path)
        want = {os.path.realpath(row.split()[1]) for row in run.stdout.decode().split("\n") if row.strip()}
        seen, queue = set(), [root]
        while queue:
            index = queue.pop()
            for module in [use.module for use in index.uses] + index.parts:
                file = program.module(index, module)
                if file is None:
                    bad.append((path.name, module, "not found"))
                elif os.path.realpath(file) not in seen:
                    seen.add(os.path.realpath(file))
                    queue.append(names.Index(file))
        if not want <= seen:
            bad.append((path.name, sorted(want - seen)[:2]))
    return not bad and programs > 30, (programs, bad[:4])


@case("hover on the name of every fn of stdlib and examples gives the source from its modifier to the {")
def _():
    bad, count = [], 0
    for path in sorted(list((ROOT / "stdlib").rglob("*.rux")) + list((ROOT / "examples").rglob("*.rux"))):
        index = names.Index(path)
        lines = path.read_text().split("\n")
        program = names.Program(names.Index, [ROOT / "stdlib"])
        for number, line in enumerate(lines):
            match = re.match(r"^((?:export |private |pure |entry |spec |worker |coro |kernel |noreturn )*)fn +([\w.:]+)", line)
            if not match:
                continue
            start = sum(len(row.encode()) + 1 for row in lines[:number])
            found = program.lookup(index, start + len(match.group(1)) + 3)
            if found is None or isinstance(found, str) or found[2] is None:
                bad.append((path.name, number + 1, "nothing"))
                continue
            shown = names.hover_text(found).split("```rux\n")[1].split("\n```")[0]
            rest = path.read_bytes()[start:].decode()
            count += 1
            if not rest.startswith(shown) or not rest[len(shown):].lstrip().startswith("{") and "extern" not in line:
                bad.append((path.name, number + 1, shown[-40:]))
    return not bad and count > 300, (count, bad[:4])


@case("a row in a file with a syntax error further down still works")
def _():
    return definition(at(main, "get(k)")) == "main.rux:fn get(i: i64) -> i64", definition(at(main, "get(k)"))


@case("the median answer on the largest compiler source is under 100 ms")
def _():
    path = max((ROOT / "rux").rglob("*.rux"), key=lambda p: p.stat().st_size)
    client.open(path)
    positions = []
    for number, line in enumerate(path.read_text().split("\n")):
        match = re.search(r"\b[a-z]\w*(?:::\w+)?\(", line)
        if match:
            positions.append({"textDocument": {"uri": path.as_uri()},
                              "position": {"line": number, "character": match.end() - 2}})
        if len(positions) == 30:
            break
    times = []
    for params in positions:
        start = time.monotonic()
        ask("hover", params)
        times.append(time.monotonic() - start)
    median = statistics.median(times)
    return len(times) == 30 and median < 0.1, "%d answers, median %.3f s" % (len(times), median)


client.close()
shutil.rmtree(WORK)
report.finish()
