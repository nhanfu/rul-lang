"""E5 of doc/design/tooling-plan.md: completion."""
import shutil
import statistics
import sys
import tempfile
import time
from pathlib import Path

from report import Report

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tools/editors/lsp"))
from client import Client

report = Report("completion")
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


(WORK / "mods").mkdir()
(WORK / "mods/shape.rux").write_text('''struct Shape { sides: i64 }
export fn area(s: i64) -> i64 { return s }
export fn corners(s: i64) -> i64 { return s }
fn hidden() -> i64 { return 0 }
''')

HEAD = '''use mods.shape
cap STDIO

struct Point { x: i64, y: i64 }
enum Colour { Red, Green }
arena points: Point len 4
const LIMIT = 10

fn width(p: Point) -> i64 { return p.x }

'''

count = [0]


def offered(body, head=HEAD):
    """the labels offered at `^` in head + body, sorted"""
    count[0] += 1
    path = WORK / ("c%d.rux" % count[0])
    text = head + body
    before, after = text.split("^")
    path.write_text(before + after)
    client.open(path)
    line = before.count("\n")
    character = len(before.split("\n")[-1].encode("utf-16-le")) // 2
    params = {"textDocument": {"uri": path.as_uri()}, "position": {"line": line, "character": character}}
    return sorted(one["label"] for one in client.request("textDocument/completion", params)["result"])


@case("`imath::` in an `ensures` offers the four ghost functions")
def _():
    found = offered("fn f(n: i64) -> i64\n  ensures result <= imath::^\n{ return n }\n")
    return found == ["ilog2", "max", "min", "pow2"], found


@case("`imath::` in a body offers no ghost function")
def _():
    found = offered("fn f(n: i64) -> i64 {\n  return imath::^\n}\n")
    return found == [], found


@case("a qualifier offers the exported items of its module")
def _():
    found = offered("fn f() -> i64 {\n  return shape::^\n}\n")
    return found == ["area", "corners"], found


@case("the fields of a parameter, a local and an arena cell")
def _():
    found = [offered("fn f(p: Point) -> i64 {\n  return p.^\n}\n"),
             offered("fn f() -> i64 {\n  let q = Point { x: 1, y: 2 }\n  return q.x^\n}\n"),
             offered("fn f() -> i64 {\n  return points[0].^\n}\n")]
    return found == [["x", "y"]] * 3, found


@case("the members of an enum")
def _():
    found = offered("fn f() -> i64 {\n  let c = Colour.^\n}\n")
    return found == ["Green", "Red"], found


@case("the capabilities after `cap` and inside `cap(..)`")
def _():
    found = [offered("cap ^\n", ""), offered("cap STDIO | ^\n", ""), offered("fn f() -> i64 cap(^) { return 0 }\n", "")]
    return all("STDIO" in one and "NET" in one and "fn" not in one for one in found), found


@case("the attributes after `@`")
def _():
    found = offered("@^\nfn f() -> i64 { return 0 }\n")
    return "bound" in found and "proved" in found and "fn" not in found, found


@case("the files of a `use` path")
def _():
    found = offered("use mods.^\n", "")
    return found == ["shape"], found


@case("a word offers the locals in scope, the items, the qualifiers and the words that fit")
def _():
    body = "fn f(first: i64) -> i64 {\n  if first > 0 {\n    let inner = 1\n  }\n  let later = 2\n  ^\n  let after = 3\n}\n"
    found = offered(body)
    wanted = ["first", "later", "width", "Point", "Colour", "points", "LIMIT", "shape", "while", "return", "len", "i64"]
    return all(name in found for name in wanted) and not {"inner", "after", "struct"} & set(found), found


@case("outside a function the item words are offered, and no local or statement")
def _():
    found = offered("^\n")
    return "fn" in found and "struct" in found and not {"while", "return", "p"} & set(found), found


@case("incomplete text gets an answer, and a comment offers nothing")
def _():
    found = [offered("fn f() -> i64 {\n  list::^"), offered("fn f() -> i64 {\n  \"open ^"),
             offered("fn f() -> i64 {\n  # p.^\n}\n"), offered("fn f( é ^")]
    return found[0] == [] and found[2] == [], [one[:5] for one in found]


@case("in a `test` block the locals and the statement words are offered")
def _():
    found = offered('test "sum" {\n  let total = 1\n  ^\n}\n')
    return "total" in found and "while" in found, found[:20]


@case("the median answer on the largest compiler source is under 100 ms")
def _():
    path = max((ROOT / "rux").rglob("*.rux"), key=lambda p: p.stat().st_size)
    lines = path.read_text().split("\n")
    rows = [(n, line) for n, line in enumerate(lines) if line.startswith("  ")][::97][:30]
    times = []
    for n, line in rows:
        params = {"textDocument": {"uri": path.as_uri()}, "position": {"line": n, "character": len(line)}}
        start = time.monotonic()
        client.request("textDocument/completion", params)
        times.append(time.monotonic() - start)
    median = statistics.median(times)
    return len(times) == 30 and median < 0.1, "%d answers, median %.3f s" % (len(times), median)


client.close()
shutil.rmtree(WORK)
report.finish()
