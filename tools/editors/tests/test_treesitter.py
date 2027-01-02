import os
import re
import shutil
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from report import Report

ROOT = Path(__file__).resolve().parents[3]
EDITORS = ROOT / "tools/editors"
TESTS = EDITORS / "tests"
SAMPLES = TESTS / "scopes"
DIFFERENCES = TESTS / "treesitter.differences"
CLI = TESTS / "node_modules/.bin/tree-sitter"
BUILD = ROOT / "rux/build"
LANGUAGES = ("rux", "rul")
ENV = {**os.environ, "NO_COLOR": "1"}
ROW = re.compile(r"(\d+):(\d+)\s*-\s*(\d+):(\d+)\s+(.*)")
report = Report("treesitter")

if not CLI.exists():
    report.check("the tree-sitter command is installed", False, f"there is no {CLI.relative_to(ROOT)}")
    report.finish()

WORK = Path(tempfile.mkdtemp(prefix="rux-treesitter-"))


def run(args, **options):
    return subprocess.run([str(a) for a in args], capture_output=True, env=ENV, **options)


def grammar(language):
    return EDITORS / f"tree-sitter-{language}"


def current(language):
    copy = WORK / "generate" / f"tree-sitter-{language}"
    (copy / "src").mkdir(parents=True)
    shutil.copy(EDITORS / "generated.json", copy.parent / "generated.json")
    for name in ("grammar.js", "tree-sitter.json"):
        shutil.copy(grammar(language) / name, copy / name)
    made = run([CLI, "generate", "--abi", "14"], cwd=copy)
    if made.returncode:
        return report.check(f"the {language} grammar generates", False, made.stderr.decode()[:600])
    stale = [
        name for name in ("src/parser.c", "src/grammar.json", "src/node-types.json")
        if not (grammar(language) / name).exists() or (grammar(language) / name).read_bytes() != (copy / name).read_bytes()
    ]
    report.check(f"the generated {language} parser in git is that of grammar.js", not stale, ", ".join(stale))


def build(language):
    library = WORK / f"{language}.so"
    made = run([CLI, "build", "-o", library, grammar(language)])
    if not report.check(f"the {language} parser compiles", made.returncode == 0, made.stderr.decode()[:600]):
        report.finish()
    return library


def tree(language, path):
    made = run([CLI, "parse", "--lib-path", LIBRARIES[language], "--lang-name", language, "--cst", path], cwd=ROOT)
    nodes = []
    for line in made.stdout.decode("utf-8", "replace").splitlines():
        m = ROW.match(line)
        if m:
            kind = m[5].split(" `")[0].split(": ", 1)[-1] if not m[5].startswith('"') else m[5]
            nodes.append((int(m[1]), int(m[2]), int(m[3]), int(m[4]), m.start(5), kind))
    return nodes


def broken(nodes):
    for row, column, _, _, _, kind in nodes:
        if "ERROR" in kind or "MISSING" in kind:
            return f"{row + 1}:{column + 1}"
    return "" if nodes else "no tree"


def offsets(source):
    return [0] + [m.end() for m in re.finditer(rb"\n", source)]


def leaves(nodes, starts):
    found, inside = [], None
    for i, (row, column, last_row, last_column, depth, kind) in enumerate(nodes):
        if inside is not None and depth > inside:
            continue
        inside = None
        span = (starts[row] + column, starts[last_row] + last_column)
        if kind == "string":
            inside = depth
        elif i + 1 < len(nodes) and nodes[i + 1][4] > depth:
            continue
        if kind != "comment" and span[0] < span[1]:
            found.append(span)
    return found


def tokens(source, dump, starts):
    row = re.compile(rb'(\d+) (\d+):(\d+) ("(?:\\[\s\S]|[^"\\\n])*"|[^\n]*)\n')
    at, found = 0, []
    while (m := row.match(dump, at)) and m[1] != b"0":
        begin = starts[int(m[2]) - 1] + int(m[3]) - 1
        found.append((begin, begin + len(m[4])))
        at = m.end()
    return found


def lowers(name, source):
    libraries = [f"--lib={ROOT / part}" for part in ("stdlib", "rux", ".")]
    return any(run([BUILD / "rux", name, *extra, *libraries], input=source, cwd=ROOT).returncode == 0
               for extra in ([], ["--module"]))


def rux_file(name):
    source = (ROOT / name).read_bytes()
    if not lowers(name, source):
        return None
    nodes = tree("rux", ROOT / name)
    if broken(nodes):
        return f"{name}:{broken(nodes)}: error node", 0
    dump = run([BUILD / "rux", "x.rux", "--tokens"], input=source, cwd=ROOT)
    starts = offsets(source)
    want, now = tokens(source, dump.stdout, starts), leaves(nodes, starts)
    if want != now:
        at = next((i for i, (a, b) in enumerate(zip(want, now)) if a != b), min(len(want), len(now)))
        where = (want[at:at + 1] or now[at:at + 1])[0]
        return f"{name}: leaf {at} at byte {where[0]}: token {want[at:at + 2]}, leaf {now[at:at + 2]}", 0
    return "", len(want)


def rul_file(name):
    source = (ROOT / name).read_bytes()
    if run([BUILD / "asm"], input=source).returncode:
        return None
    nodes = tree("rul", ROOT / name)
    return (f"{name}:{broken(nodes)}: error node" if broken(nodes) else ""), 0


def tracked(suffix):
    return run(["git", "ls-files", "-z", f"*.{suffix}"], cwd=ROOT).stdout.decode().split("\0")[:-1]


def corpus():
    with ThreadPoolExecutor(os.cpu_count()) as pool:
        rux = [r for r in pool.map(rux_file, tracked("rux")) if r]
        rul = [r for r in pool.map(rul_file, tracked("rul")) if r]
    wrong = [w for w, _ in rux if w]
    report.check(f"{len(rux)} Rux files that rux lowers parse, and their leaves are the {sum(n for _, n in rux)} tokens of rux --tokens",
                 not wrong and len(rux) > 1400, f"{len(wrong)} files\n" + "\n".join(wrong[:12]))
    wrong = [w for w, _ in rul if w]
    report.check(f"{len(rul)} Rul files that asm accepts parse", not wrong and len(rul) > 500,
                 f"{len(wrong)} files\n" + "\n".join(wrong[:12]))


SCOPE_GROUPS = (
    ("comment", "comment"), ("constant.character.escape", "escape"), ("invalid.illegal.escape", "escape"), ("string", "string"),
    ("constant.numeric", "number"), ("keyword.control", "keyword"), ("keyword.other", "keyword"), ("keyword.operator", "operator"),
    ("storage.type.primitive", "type"), ("storage.modifier.attribute", "attribute"), ("punctuation.attribute", "attribute"),
    ("storage", "keyword"), ("punctuation", "punctuation"), ("entity.name.function", "function"), ("entity.name.type", "type"),
    ("entity.name.namespace", "module"), ("entity.name.label", "label"), ("entity.other.attribute-name", "property"),
    ("support.function", "function"), ("support.constant", "constant"), ("constant", "constant"), ("variable", "variable"),
)
CAPTURE_GROUPS = (
    ("string.escape", "escape"), ("keyword", "keyword"), ("type", "type"), ("function", "function"), ("constant", "constant"),
    ("punctuation", "punctuation"), ("variable.member", "variable"), ("variable", "variable"), ("comment", "comment"),
    ("string", "string"), ("number", "number"), ("operator", "operator"), ("module", "module"), ("label", "label"),
    ("attribute", "attribute"), ("property", "property"),
)


def group(table, name):
    return next((g for prefix, g in table if name == prefix or name.startswith(prefix + ".")), name)


def captures(language, path):
    query = grammar(language) / "queries/highlights.scm"
    made = run([CLI, "query", "--lib-path", LIBRARIES[language], "--lang-name", language, query, path], cwd=ROOT)
    found, pattern = [], 0
    for line in made.stdout.decode("utf-8", "replace").splitlines():
        if m := re.match(r"\s*pattern: (\d+)", line):
            pattern = int(m[1])
        elif m := re.match(r"\s*capture: (?:\d+ - )?([\w.]+), start: \((\d+), (\d+)\), end: \((\d+), (\d+)\)", line):
            if not m[1].startswith("_"):
                found.append(((int(m[2]), int(m[3])), (int(m[4]), int(m[5])), pattern, m[1]))
    return made.returncode, found, made.stderr.decode()


def colors(language, path):
    code, found, error = captures(language, path)
    if code:
        return [f"{path.name}: the query fails: {error[:300]}"]
    lines = path.read_bytes().split(b"\n")
    differences = []
    for row in path.with_name(path.name + ".scopes").read_text().split("\n"):
        if not row:
            continue
        place, length, scope, text = row.split(" ", 3)
        line, column = (int(n) for n in place.split(":"))
        chars = lines[line - 1].decode("utf-8", "replace")
        start = len(chars[:column - 1].encode())
        start += len(text) - len(text.lstrip())
        end = start + len(text.strip().encode())
        if start >= end:
            continue
        holding = [c for c in found if c[0] <= (line - 1, start) and c[1] >= (line - 1, end)]
        if holding:
            smallest = min(holding, key=lambda c: (c[1][0] - c[0][0], c[1][1] - c[0][1]))
            name = max((c for c in holding if c[:2] == smallest[:2]), key=lambda c: c[2])[3]
        else:
            name = "none"
        want, now = group(SCOPE_GROUPS, scope.rsplit(".", 1)[0]), group(CAPTURE_GROUPS, name)
        if want != now:
            differences.append(f"{path.name} {place} {text.strip()} textmate={want} treesitter={now}")
    return differences


for language in LANGUAGES:
    current(language)
LIBRARIES = {language: build(language) for language in LANGUAGES}
samples = sorted(p for p in SAMPLES.iterdir() if p.suffix[1:] in LANGUAGES)
treeless = [f"{p.name}:{broken(tree(p.suffix[1:], p))}" for p in samples if broken(tree(p.suffix[1:], p))]
report.check(f"the {len(samples)} samples have a tree", not treeless, " ".join(treeless))
differences = "".join(d + "\n" for p in samples for d in colors(p.suffix[1:], p))
if sys.argv[1:] == ["--bless"]:
    DIFFERENCES.write_text(differences)
known = DIFFERENCES.read_text() if DIFFERENCES.exists() else ""
new = sorted(set(differences.splitlines()) ^ set(known.splitlines()))
report.check(f"the colors of the samples are those of TextMate, but for the {len(known.splitlines())} of treesitter.differences",
             differences == known, "\n".join(new[:12]))
corpus()
shutil.rmtree(WORK)
report.finish()
