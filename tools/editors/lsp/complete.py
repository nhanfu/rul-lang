"""Completion for one position of a .rux file (doc/design/tooling-plan.md 4.7). The text is often incomplete at
this moment, so only the line before the cursor and the index of 4.6 are used."""
import re

import index as names

FUNCTION, FIELD, VARIABLE, MODULE, ENUM, KEYWORD, CONSTANT, MEMBER, STRUCT = 3, 5, 6, 9, 13, 14, 21, 20, 22
KINDS = {"fn": FUNCTION, "extern": FUNCTION, "const": CONSTANT, "struct": STRUCT, "type": STRUCT, "trait": STRUCT,
         "enum": ENUM, "arena": VARIABLE, "data": CONSTANT}
GHOSTS = {"imath::min": "(a, b)", "imath::max": "(a, b)", "imath::ilog2": "(x)", "imath::pow2": "(n)"}
CLAUSE = re.compile(r"\b(requires|ensures|invariant|cost|cost_min|iterations|decreases)\b")
STATEMENTS = ("statement", "binding", "call")
TOP = ("item", "item_modifier", "struct_modifier", "fn_modifier", "entry_item", "fn_item", "type_item", "use_item",
       "region_item", "chan_item", "cap_item", "impl_item", "default_item", "lemma_item", "extern_item", "data_item")


def words(*groups):
    return sorted({word for group in groups for word in names.GROUPS.get(group, [])})


def entry(label, kind, detail=""):
    return {"label": label, "kind": kind, **({"detail": detail} if detail else {})}


def signature(index, item):
    return " ".join(index.text(item.start, item.end).split())[:120]


def items_of(program, index):
    """name -> (index, item) of the file and of its `part` files"""
    found = {name: (index, item) for name, item in index.items.items()}
    for part in index.parts:
        file = program.module(index, part)
        if file:
            other = program.read(file)
            for name, item in other.items.items():
                found.setdefault(name, (other, item))
    return found


def module_items(program, index, use):
    """name -> (index, item) that the module of `use` offers: the exported items, or all when none says export"""
    file = program.module(index, use.module)
    if not file:
        return {}
    found = items_of(program, program.read(file))
    exported = {name: pair for name, pair in found.items()
                if any(pair[0].words[j] == "export" for j in range(pair[1].start, pair[1].name_at))}
    return exported or {name: pair for name, pair in found.items() if pair[1].kind != "arena"}


def listed(found, prefix=""):
    return [entry(name[len(prefix):], KINDS.get(item.kind, VARIABLE), signature(index, item))
            for name, (index, item) in found.items() if name.startswith(prefix)]


def member_list(owner, item):
    kind = MEMBER if item.kind == "enum" else FIELD
    return [entry(name, kind, "%s %s" % (item.kind, item.name)) for name in item.members]


def find_item(program, index, name):
    """the struct or enum called `name`, as seen from the file: (index, item) or None"""
    found = items_of(program, index).get(name)
    if found:
        return found
    short = name.split("::")[-1]
    for use in index.uses:
        if name in use.names or name.startswith(use.qualifier + "::"):
            pair = module_items(program, index, use).get(short)
            if pair:
                return pair
    return None


def type_of(program, index, declared):
    """the struct that the declaration at token `declared` names: `x: T`, `x: &[T; n]`, `let x = T { .. }`"""
    if declared + 2 >= len(index.words) or index.words[declared + 1] not in (":", "="):
        return None
    line = index.tokens[declared].line
    for j in range(declared + 2, len(index.words)):
        if index.tokens[j].line != line or index.words[j] in (",", ")", "{", "="):
            return None
        if index.tokens[j].kind == names.IDENT:
            found = find_item(program, index, index.words[j].split(".")[0])
            if found and found[1].kind == "struct":
                return found
    return None


def last_token(index, offset):
    """the last token that starts before `offset`"""
    i = 0
    while i + 1 < len(index.tokens) and index.starts[i + 1] < offset:
        i += 1
    return i


def fields(program, index, offset, name):
    """the list after `name.`: members of an enum, or fields of the struct of a local or an arena"""
    found = find_item(program, index, name)
    if found and found[1].kind == "enum":
        return member_list(*found)
    declared = index.local(name, last_token(index, offset))
    if declared is None:
        arena = index.items.get(name)
        declared = arena.name_at if arena and arena.kind == "arena" else None
    if declared is None:
        return []
    found = type_of(program, index, declared)
    return member_list(*found) if found else []


def module_paths(program, index, folder):
    """the files of `use folder.NAME`"""
    found = set()
    for base in [index.path.parent, index.path.parent.parent] + program.search:
        directory = base.joinpath(*folder.split("."))
        if directory.is_dir():
            found.update(file.stem for file in directory.glob("*.rux"))
    return [entry(name, MODULE) for name in sorted(found)]


def every_word(program, index, offset, in_body):
    found = []
    if in_body:
        for name in index.locals(last_token(index, offset)):
            found.append(entry(name, VARIABLE, "local"))
    found += listed(items_of(program, index))
    for use in index.uses:
        found.append(entry(use.qualifier, MODULE, use.module))
        offered = module_items(program, index, use) if use.names else {}
        for name in use.names:
            pair = offered.get(name)
            found.append(entry(name, KINDS.get(pair[1].kind, VARIABLE) if pair else MODULE, use.module))
    found += [entry(word, KEYWORD) for word in words(*(STATEMENTS if in_body else TOP))]
    found += [entry(word, STRUCT) for word in words("type")]
    if in_body:
        found += [entry(word, FUNCTION, "built-in") for word in words("builtin")]
    unique = {}
    for one in found:
        unique.setdefault(one["label"], one)
    return list(unique.values())


def complete(program, index, offset):
    start = index.data.rfind(b"\n", 0, offset) + 1
    line = index.data[start:offset].decode("utf-8", "replace")
    if "#" in re.sub(r'"(\\.|[^"\\])*"', '""', line):
        return []
    i = last_token(index, offset)
    item, body = index.function_at(i)
    in_body = False
    if item is not None and i >= body and index.starts[body] < offset:
        close = index._closing(body)
        in_body = index.words[close] != "}" or offset <= index.starts[close]
    use = re.match(r"\s*(?:export\s+)?use\s+([\w.]*?)\.\w*$", line)
    if use:
        return module_paths(program, index, use.group(1))
    if re.search(r"@\w*$", line):
        return [entry(word, KEYWORD, "attribute") for word in words("attribute")]
    if re.search(r"(?:^|[^\w.])cap\s*\([\w\s,|]*$|(?:^|[^\w.])cap\s+(?:\w+\s*\|\s*)*\w*$", line):
        return [entry(word, CONSTANT, "capability") for word in words("capability", "capability_auto")]
    qualified = re.search(r"(?<![\w.:])([A-Za-z_]\w*)::([\w.]*)$", line)
    if qualified:
        q = qualified.group(1)
        if q == "imath" and not in_body and CLAUSE.search(index.data[:offset].decode("utf-8", "replace")[-400:]):
            return [entry(word[len("imath::"):], FUNCTION, word + GHOSTS.get(word, "")) for word in words("ghost")]
        found = listed(items_of(program, index), q + "::")
        for used in index.uses:
            if used.qualifier == q:
                found += listed(module_items(program, index, used))
        return found
    dotted = re.search(r"(?<![\w.:])([A-Za-z_]\w*)(?:\[[^\]]*\])?\.\w*$", line)
    if dotted:
        return fields(program, index, offset, dotted.group(1))
    return every_word(program, index, offset, in_body)
