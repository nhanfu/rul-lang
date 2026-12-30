import ast
import copy
import types

CONDITIONS = ("form", "limit", "need")
HELPERS = ("contradiction", "hyp_number", "inherited", "exact_hyps", "only_through_apps", "cells_supported", "laws_supported",
           "sources_complete", "declared_together", "body_hyps_or_images")

CHANGED = [
    ("tightening rounds up", "value[1] // divisor", "-(-value[1] // divisor)"),
    ("negated goal without the minus one", "return add(number(-1), value, -1)", "return add(number(0), value, -1)"),
    ("negated goal with minus two", "return add(number(-1), value, -1)", "return add(number(-2), value, -1)"),
    ("dependence is not followed", "self.dependence[key] = any(self.depends(other, name) for other in depends_directly(self.file, node))",
     "self.dependence[key] = name in depends_directly(self.file, node)"),
    ("an earlier store is not seen", " + [(region, version - 1)]", ""),
    ("R5 takes every tag", 'value == case or tag == "cell"', 'value == case or tag'),
    ("R5 forgets the second case", "((first, split), (second, negated(split)))", "((first, split),)"),
    ("R11 keeps the app atoms", "other = found\n", "pass\n"),
    ("the image keeps the products", "elif name in self.file.monos.get(other, ()):", "elif False:"),
    ("a stored value has the wrong sign", "variable(new), value if case == 2", "variable(new), add(ZERO, value, -1) if case == 2"),
    ("the recurrence forgets its constant", "value = add(value, number(-constant))", "pass"),
    ("the value of a spec function is one step off", "range(argument - 1)", "range(argument)"),
    ("a refused obligation counts as accepted", "item.reason = str(fault)", "item.reason = str(fault); item.accepted = True"),
]


def called(node):
    if isinstance(node, ast.Expr) and isinstance(node.value, ast.Call):
        function = node.value.func
        if isinstance(function, ast.Name):
            return function.id
        if isinstance(function, ast.Attribute):
            return function.attr
    return None


def label(node, function, part=""):
    texts = [ast.unparse(argument) for argument in node.value.args[1:]]
    return "%s %s %s%s" % (function, called(node), " ".join(texts), part)


class Remover(ast.NodeTransformer):
    def __init__(self, line, column, part):
        self.place = line, column
        self.part = part

    def visit_Expr(self, node):
        if (node.lineno, node.col_offset) != self.place:
            return node
        if self.part is None:
            return ast.copy_location(ast.Pass(), node)
        condition = node.value.args[0]
        del condition.values[self.part]
        return node


def sites(tree):
    for function in ast.walk(tree):
        if not isinstance(function, ast.FunctionDef):
            continue
        for node in ast.walk(function):
            name = called(node)
            if name in CONDITIONS or name in HELPERS:
                yield node, None, label(node, function.name)
                condition = node.value.args[0] if node.value.args else None
                if name in CONDITIONS and isinstance(condition, ast.BoolOp) and isinstance(condition.op, ast.And):
                    for part in range(len(condition.values)):
                        yield node, part, label(node, function.name, " part %d" % (part + 1))


def variants(path):
    source = open(path, encoding="utf-8").read()
    tree = ast.parse(source)
    seen = set()
    for node, part, name in list(sites(tree)):
        key = node.lineno, node.col_offset, part
        if key in seen:
            continue
        seen.add(key)
        changed = ast.fix_missing_locations(Remover(node.lineno, node.col_offset, part).visit(copy.deepcopy(tree)))
        yield "%s (line %d)" % (name, node.lineno), ast.unparse(changed)
    for name, old, new in CHANGED:
        if source.count(old) != 1:
            raise SystemExit("weaken: the text of '%s' occurs %d times" % (name, source.count(old)))
        yield name, source.replace(old, new)


def load(source):
    module = types.ModuleType("weakened_checker")
    exec(compile(source, "weakened_checker", "exec"), module.__dict__)
    return module.check
