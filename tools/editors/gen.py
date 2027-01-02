import argparse
import json
import re
import sys
from pathlib import Path

from grammar import rul_grammar, rux_grammar
from treesitter import for_helix, rul_highlights, rux_highlights

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent


class GenError(Exception):
    pass


def unescape(text):
    named = {"n": "\n", "t": "\t", "r": "\r", "0": "\0"}
    return re.sub(
        r"\\x([0-9a-fA-F]{2})|\\(.)",
        lambda m: chr(int(m[1], 16)) if m[1] else named.get(m[2], m[2]),
        text,
        flags=re.S,
    )


def constants(source):
    pairs = re.findall(r'^\s*(K_\w+)\s*=\s*"((?:\\.|[^"\\])*)"', source, re.M)
    return {name: unescape(text) for name, text in pairs}


def functions(source):
    code = re.sub(r"(?m)^\s*#.*$", "", source)
    for part in re.split(r"(?m)^(?=(?:\w+ )*fn )", code):
        head = re.match(r"(?:\w+ )*fn ([\w:]+)\(", part)
        if head:
            yield head[1], part


def compared(source, config):
    call = re.compile(r"\b(?:%s)\(" % "|".join(map(re.escape, config["comparers"])))
    found, readers, forwards = {}, set(), set()
    for name, body in functions(source):
        reads = re.search(r"r_src\[|\brx::bat\(|\brx::tkbyte\(", body)
        if reads and "d0[" in body:
            readers.add(name)
        rest = body.split("\n", 1)[1]
        for m in call.finditer(rest):
            end, depth = m.end(), 1
            while depth:
                depth += {"(": 1, ")": -1}.get(rest[end], 0)
                end += 1
            names = re.findall(r'"(K_\w+)\.off"', rest[m.end():end])
            if not names:
                forwards.add(name)
            for constant in names:
                found.setdefault(constant, name)
    return found, readers, forwards


def packed_words(text):
    lists, at = {}, 0
    while at < len(text) and ord(text[at]):
        size = ord(text[at + 3])
        lists.setdefault(ord(text[at]), []).append((ord(text[at + 1]) + 256 * ord(text[at + 2]), text[at + 4:at + 4 + size]))
        at += 4 + size
    return lists


def punctuation(text, source):
    # a module names the kind without quotes (defs::T_SHRS, module-state.md section 12)
    special = re.findall(r'rx::tok\("?(T_SHRS|T_LTU|T_GTU)\b', source)
    kinds = dict(re.findall(r"(?m)^const (T_\w+) = (\d+)$", source))
    spell = {"T_SHRS": ">>s", "T_LTU": "<u", "T_GTU": ">u"}
    marks = [{"text": spell[name], "kind": int(kinds[name])} for name in special]
    for i in range(0, len(text), 5):
        row = text[i:i + 5]
        marks.append({"text": row[:ord(row[4])], "kind": ord(row[3])})
    return marks


def unique(words):
    return list(dict.fromkeys(words))


def manifest_lists(rux, table, capabilities):
    """Review C5 of 9e8c2df8: the word lists of the manifest (K_PK_* constants of the form `a|b|`) are listed in
    words.json, and the capability words of the manifest are the capability group without NONE, in its order:
    rx::pk_mask takes bit i of a capability from its place i in K_PK_CAPS, as rx::capval does from the group."""
    problems = []
    found = {name for name, text in rux.items() if name.startswith("K_PK_") and re.fullmatch(r"(?:[\w.\-]+\|)+", text)}
    known = set(table["manifest_lists"])
    for name in sorted(found - known):
        problems.append(f"{name} ({rux[name]!r}) is a word list of the manifest and is not listed in words.json")
    for name in sorted(known - found):
        problems.append(f"{name} is listed in words.json as a word list of the manifest, but rux/rux.rux has no such list")
    caps = table["manifest_capabilities"]
    words = rux.get(caps, "").split("|")[:-1]
    if words != [w for w in capabilities if w != "NONE"]:
        problems.append(f"{caps} {words} is not the capability group without NONE, in its order: {capabilities}")
    return problems


def whole(root, main, prefix=None):
    """The text of a program with its modules and their parts found beside it (doc/design/module-state.md, sections 12
    and 13: rux.rux uses rux/rx/*.rux, asm.rux uses rux/am/*.rux). With a prefix such as "rx::", the modules read as the
    one file they were cut from: `fn NAME` is `fn rx::NAME`, a call `m::NAME(regions, ..)` is `rx::NAME(..)`, a region
    parameter is dropped and `defs::X` is `X`."""
    path = root / main
    text = path.read_text()
    use = re.compile(r"(?m)^(?:use|part) (\w+)\.(\w+)$")
    todo, seen, texts = use.findall(text), set(), []
    while todo:
        d, f = todo.pop(0)
        file = path.parent / d / (f + ".rux")
        if file in seen or not file.exists():
            continue
        seen.add(file)
        t = file.read_text()
        texts.append((d, t))
        todo += use.findall(t)
    if prefix is None:
        return "\n".join([text] + [t for _, t in texts])
    names = set()
    for _, t in texts:
        names |= set(re.findall(r"(?m)^(?:\w+ )*fn (\w+)\(", t))
    units = {file.stem for file in seen}
    out = [text]
    for _, t in texts:
        t = re.sub(r"\br_\w+: (?:region|arena) \w+(?:, |(?=\)))", "", t)
        t = re.sub(r"(?<![\w:])(?:%s)::(\w+)\(" % "|".join(sorted(units)), r"\1(", t)
        t = t.replace("defs::", "")
        t = re.sub(r"(?<![\w:])(%s)\(" % "|".join(sorted(names, key=len, reverse=True)), prefix + r"\1(", t)
        t = re.sub(re.escape(prefix) + r"(\w+)\((?:r_\w+, )*(?:r_\w+(?=\)))?", prefix + r"\1(", t)
        out.append(t)
    return "\n".join(out)


def collect(root, config):
    rux_source = whole(root, "rux/rux.rux", "rx::")
    asm_source = whole(root, "rux/asm.rux")
    rux, table = constants(rux_source), config["rux"]
    problems, owner, groups = [], {}, {}
    for group, names in table["groups"].items():
        for name in names:
            if name in owner:
                problems.append(f"{name} is in two groups: {owner[name]} and {group}")
            owner[name] = group
            if name not in rux:
                problems.append(f"{name} of the group {group} is not in rux/rux.rux")
        groups[group] = unique(rux[n] for n in names if n in rux)
    found, readers, forwards = compared(rux_source, table)
    for name, function in sorted(found.items()):
        if name not in owner:
            problems.append(f"{name} ({rux.get(name)!r}, compared in {function}) has no group")
    for name in sorted(set(owner) - set(found)):
        problems.append(f"{name} has a group but is compared with no token")
    for label, now, known in (
        ("reads the source and the constants", readers, table["readers"]),
        ("compares a token with a word that is not a constant", forwards, table["forwards"]),
    ):
        for name in sorted(now - set(known)):
            problems.append(f"{name} {label} and is not listed in words.json")
        for name in sorted(set(known) - now):
            problems.append(f"{name} is listed in words.json, but no longer {label}")
    for group, name in ((g, n) for g, t in table["tables"].items() for n in ([t] if isinstance(t, str) else t)):
        words = [line.split(" ")[0] for line in rux.get(name, "").splitlines()]
        if not words:
            problems.append(f"the table {name} is empty or missing")
        groups[group] = unique(groups.get(group, []) + words)
    problems += manifest_lists(rux, table, groups.get("capability", []))
    lists = packed_words(constants(asm_source).get("K_WORDS", ""))
    rul, listed = {}, set()
    for group, number in config["rul"]["groups"].items():
        if number in listed:
            problems.append(f"the list {number} of K_WORDS is in two groups")
        listed.add(number)
        if number not in lists:
            problems.append(f"the list {number} of the group {group} is not in K_WORDS")
        rul[group] = unique(word for _, word in lists.get(number, []))
    for number in sorted(set(lists) - listed):
        problems.append(f"the list {number} of K_WORDS has no group: {lists[number][:6]}")
    for group, (number, *values) in config["rul"]["picks"].items():
        rul[group] = unique(word for v, word in lists.get(number, []) if v in values)
        if not rul[group]:
            problems.append(f"the list {number} of K_WORDS has none of {values} for {group}")
    if problems:
        raise GenError("\n".join(problems))
    groups.pop("ignored", None)
    rul.pop("ignored", None)
    return {"rux": groups, "rul": rul, "punctuation": punctuation(rux["K_PUNCT"], rux_source)}


def outputs(words):
    rux = dict(words["rux"], effect_state=words["rul"]["state"])
    queries = {
        "rux": rux_highlights(rux, words["punctuation"], node_types("tree-sitter-rux")),
        "rul": rul_highlights(words["rul"]),
    }
    trees = {f"tree-sitter-{name}/queries/highlights.scm": text for name, text in queries.items()}
    trees |= {f"tree-sitter-{name}/queries/helix/highlights.scm": for_helix(text) for name, text in queries.items()}
    return trees | {
        "generated.json": words,
        "vscode/syntaxes/rux.tmLanguage.json": rux_grammar(rux, words["punctuation"]),
        "vscode/syntaxes/rul.tmLanguage.json": rul_grammar(words["rul"]),
    }


def node_types(grammar):
    return json.loads((HERE / grammar / "src/node-types.json").read_text())


def render(value):
    if isinstance(value, str):
        return value
    return json.dumps(value, indent=1, ensure_ascii=False) + "\n"


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--root", type=Path, default=ROOT)
    args = parser.parse_args()
    config = json.loads((HERE / "words.json").read_text())
    try:
        words = collect(args.root, config)
    except GenError as error:
        print(error, file=sys.stderr)
        return 1
    stale = 0
    for name, value in outputs(words).items():
        path, text = HERE / name, render(value)
        if args.check:
            if not path.exists() or path.read_text() != text:
                print(f"tools/editors/{name} differs from the compiler sources; run python3 tools/editors/gen.py", file=sys.stderr)
                stale = 1
        else:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text)
    return stale


if __name__ == "__main__":
    sys.exit(main())
