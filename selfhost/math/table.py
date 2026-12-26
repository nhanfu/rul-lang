import re
import sys

TOKEN = re.compile(r"\s*(=>|<=|==|<|[-+*/(),]|\d+|[A-Za-z_]\w*)")
LEVEL = {"=>": 1, "or": 2, "and": 3, "<=": 4, "<": 4, "==": 4, "+": 5, "-": 5, "*": 6, "/": 6}
LEAN = {"or": "∨", "and": "∧", "<=": "≤", "==": "=", "=>": "→"}
RUX = {"or": "||", "and": "&&"}
MAX = {"i64": 2 ** 63 - 1}


class Fault(Exception):
    pass


def parse(text):
    words = []
    place = 0
    text = text.strip()
    while place < len(text):
        found = TOKEN.match(text, place)
        if not found:
            raise Fault("cannot read `%s`" % text)
        words.append(found.group(1))
        place = found.end()
    words.append(None)

    def take(want=None):
        word = words.pop(0)
        if word is None or (want and word != want):
            raise Fault("cannot read `%s`" % text)
        return word

    def atom():
        word = take()
        if word == "(":
            inside = level(1)
            take(")")
            return inside
        if word.isdigit():
            return ("number", int(word))
        if not re.match(r"[A-Za-z_]", word) or word in LEVEL:
            raise Fault("cannot read `%s`" % text)
        if words[0] != "(":
            return ("name", word)
        take("(")
        arguments = [level(5)]
        while words[0] == ",":
            take(",")
            arguments.append(level(5))
        take(")")
        return ("call", word, arguments)

    def level(least):
        left = atom()
        while words[0] in LEVEL and LEVEL[words[0]] >= least:
            sign = take()
            left = (sign, left, level(LEVEL[sign] + 1))
        return left

    result = level(1)
    if words[0] is not None:
        raise Fault("cannot read `%s`" % text)
    return result


def parts(tree):
    return parts(tree[1]) + parts(tree[2]) if tree[0] == "and" else [tree]


def split(tree):
    return (parts(tree[1]), tree[2]) if tree[0] == "=>" else ([], tree)


def names(tree):
    if tree[0] == "name":
        return [tree[1]]
    if tree[0] == "number":
        return []
    inner = tree[2] if tree[0] == "call" else tree[1:]
    return list(dict.fromkeys(name for part in inner for name in names(part)))


def show(tree, signs, call, least=0):
    if tree[0] in ("name", "number"):
        return str(tree[1])
    if tree[0] == "call":
        return call(tree, least)
    level = LEVEL[tree[0]]
    text = "%s %s %s" % (show(tree[1], signs, call, level), signs.get(tree[0], tree[0]), show(tree[2], signs, call, level + 1))
    return "(%s)" % text if level < least else text


def lean(tree):
    def call(node, least):
        text = " ".join([node[1]] + [show(argument, LEAN, call, 9) for argument in node[2]])
        return "(%s)" % text if least == 9 else text

    hyps, goal = split(tree)
    found = names(tree)
    steps = [show(part, LEAN, call, 2) for part in hyps] + [show(goal, LEAN, call)]
    return ("∀ %s : Int, " % " ".join(found) if found else "") + " → ".join(steps)


def rux_call(function):
    def call(node, least):
        if function and node[1] == function["short"] and node[2] == [("name", name) for name, _ in function["parameters"]]:
            return "result"
        if node[1] == "pow2":
            return "power(%s)" % show(node[2][0], RUX, call)
        raise Fault("a contract cannot use `%s` with these arguments" % node[1])

    return call


def rux(tree, function=None):
    return show(tree, RUX, rux_call(function))


def negated(tree):
    if tree[0] == "<=":
        return ("<", tree[2], tree[1])
    if tree[0] == "<":
        return ("<=", tree[2], tree[1])
    raise Fault("this condition cannot be written in a contract")


def ensures(function, law):
    hyps, goal = split(law["tree"])
    text = rux(goal, function)
    for part in hyps:
        if part not in function["domain"] + function["range"]:
            text += " || " + rux(negated(part), function)
    return text


def rows(text, title):
    found = re.search(r"^## %s$(.*?)(?=^## |\Z)" % re.escape(title), text, re.M | re.S)
    if not found:
        raise Fault("the table has no section `%s`" % title)
    lines = [line for line in found.group(1).splitlines() if line.startswith("|")]
    if len(lines) < 3:
        raise Fault("the section `%s` has no table" % title)
    head = [cell.strip() for cell in lines[0].strip("|").split("|")]
    for line in lines[2:]:
        cells = [cell.strip().strip("`") for cell in line.strip().strip("|").split("|")]
        if len(cells) != len(head):
            raise Fault("the row `%s` has %d cells, not %d" % (line, len(cells), len(head)))
        yield dict(zip(head, cells))


def conditions(text):
    return [] if text == "-" else parts(parse(text))


def read(path):
    with open(path, encoding="utf-8") as handle:
        text = handle.read()
    functions = {}
    for row in rows(text, "Functions"):
        short = row["Function"].split("::")[-1]
        functions[short] = {
            "short": short,
            "name": row["Function"],
            "parameters": [tuple(part.strip().split(": ")) for part in row["Parameters"].split(",")],
            "domain": conditions(row["Domain"]),
            "range": conditions(row["Largest value"]),
            "value": None if row["Value"] == "-" else parse(row["Value"]),
        }
    laws = []
    for row in rows(text, "Laws"):
        law = {"name": row["Law"], "function": row["Function"], "use": row["Contract"], "tree": parse(row["Statement"])}
        if law["function"] not in functions or law["use"] not in ("yes", "spec", "no"):
            raise Fault("the row of `%s` is wrong" % law["name"])
        if law["name"] in [other["name"] for other in laws]:
            raise Fault("two laws are named `%s`" % law["name"])
        laws.append(law)
    for function in functions.values():
        types = dict(function["parameters"])
        for limit in function["range"]:
            if limit[0] != "<=" or limit[1][0] != "name" or limit[2] != ("number", MAX[types[limit[1][1]]]):
                raise Fault("`%s` is not the largest value of a type" % rux(limit))
    return functions, laws


def spec_text(laws):
    lines = ["spec fn power(k: i64) -> i64 {"]
    for law in laws:
        if law["use"] != "spec":
            continue
        hyps, goal = split(law["tree"])
        if goal[0] != "==" or goal[1][:2] != ("call", "pow2"):
            raise Fault("`%s` is not an equation of pow2" % law["name"])
        value = rux(goal[2])
        if not hyps:
            lines += ["  if k == %s {" % rux(goal[1][2][0]), "    return %s" % value, "  }"]
        else:
            if hyps != [("<=", ("number", 2), ("name", "k"))] or goal[1][2] != [("name", "k")]:
                raise Fault("`%s` is not a step of pow2" % law["name"])
            lines.append("  return %s" % value)
    return "\n".join(lines + ["}"])


def contract(function, laws):
    text = ["fn %s(%s) -> i64" % (function["short"], ", ".join("%s: %s" % pair for pair in function["parameters"]))]
    text += ["  requires " + rux(part) for part in function["domain"]]
    text += ["  ensures " + ensures(function, law) for law in laws if law["function"] == function["short"] and law["use"] == "yes"]
    if function["value"]:
        text.append("  ensures result == " + rux(function["value"]))
    return "\n".join(text + ["{"])


def blocks(source):
    return dict((found.group(2), found.group(0)) for found in re.finditer(r"^(?:spec |pure )?(fn) (\w+)\(.*?^}$", source, re.M | re.S))


def check_rux(functions, laws, source):
    faults = []
    have = blocks(source)
    want = set(functions) | {"power", "stop"}
    for name in sorted(want ^ set(have)):
        faults.append("Rux: the function `%s` is only in the %s" % (name, "table" if name in want else "source"))
    if have.get("power") != spec_text(laws):
        faults.append("Rux: `spec fn power` is not the definition of the table")
    for name, function in functions.items():
        if name not in have:
            continue
        need = contract(function, laws).split("\n")
        got = have[name].split("\n{")[0].split("\n") + ["{"]
        for line in need:
            if line not in got:
                faults.append("Rux: `%s` lacks `%s`" % (name, line.strip()))
        for line in got:
            if line not in need:
                faults.append("Rux: `%s` has `%s`, which is not in the table" % (name, line.strip()))
    return faults


def check_lean(laws, source):
    faults = []
    have = dict(re.findall(r"^theorem (\w+) : (.*?) :=", source, re.M | re.S))
    need = dict((law["name"], lean(law["tree"])) for law in laws)
    for name in sorted(set(re.findall(r"^\s*(?:@\[[^\]]*\]\s*)?(?:protected\s+)?theorem (\S+)", source, re.M)) - set(need)):
        faults.append("Lean: the theorem `%s` is not in the table" % name)
    for name, statement in need.items():
        if name not in have:
            faults.append("Lean: no theorem `%s`" % name)
        elif have[name] != statement:
            faults.append("Lean: `%s` says `%s`, the table says `%s`" % (name, have[name], statement))
    return faults


def lean_uses(laws, module, space):
    lines = ["import " + module, "namespace %s" % space]
    lines += ["example : %s := %s" % (lean(law["tree"]), law["name"]) for law in laws]
    lines += ["#print axioms " + law["name"] for law in laws]
    return "\n".join(lines + ["end " + space, ""])


def main(arguments):
    command, path = arguments[0], arguments[1]
    try:
        functions, laws = read(path)
        if command == "lean":
            print(lean_uses(laws, "RulSem.Math", "RulSem.Math"), end="")
            return 0
        if command == "show":
            print(spec_text(laws))
            for function in functions.values():
                print(contract(function, laws))
            for law in laws:
                print("theorem %s : %s" % (law["name"], lean(law["tree"])))
            return 0
        faults = []
        for name, check in (("rux", check_rux), ("lean", check_lean)):
            place = arguments[2 if name == "rux" else 3]
            try:
                with open(place, encoding="utf-8") as handle:
                    source = handle.read()
            except OSError:
                faults.append("%s: no file %s" % (name.capitalize(), place))
                continue
            faults += check(functions, laws, source) if name == "rux" else check(laws, source)
    except (Fault, KeyError) as fault:
        faults = ["table: %s" % fault]
    for fault in faults:
        print("FAIL " + fault)
    print("table: functions=%d laws=%d fail=%d" % (len(functions), len(laws), len(faults)) if faults == [] or "functions" in locals() else "table: not read")
    return 1 if faults else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
