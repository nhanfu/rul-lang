#!/usr/bin/env python3
# selfhost/tools/rul2rux/opfix.py: rewrite the op_X(args) calls of a Rux source to the Rux operator that lowers to
# the same single node with the same operand order (the readability pass after the cut-over).
#
#   op_Add(a, b) -> a + b     op_Sub -> -   op_Mul -> *    op_Div -> /     op_Rem -> %
#   op_BitAnd -> &   op_BitOr -> |   op_BitXor -> ^   op_Shl -> <<   op_ShrU -> >>   op_ShrS -> >>s
#   op_CmpLt -> <    op_CmpLtU -> <u   op_CmpEq -> ==   op_MaskAnd -> &&   op_MaskOr -> ||
#   op_MaskNot(a) -> !a      op_Cast(a) -> i64(a)      op_Cast("i64x1", a) -> i64(a) (also u8x1, f64x1)
# Not mapped: op_CmpGt (`a > b` lowers to CmpLt with the operands swapped), `!=` and `<=` (two nodes),
# and any other op_ name. Every operand that is itself an operator expression is parenthesized, so the
# result parses to the same tree. Lines inside `asm { }` blocks, comments and string literals are not touched.
#
# Usage:
#   opfix.py < x.rux > y.rux                  rewrite every mappable site
#   opfix.py --keep L:N [--keep ...] < x.rux  keep the N-th op_ call of line L (1-based, in source order) as it is
#   opfix.py --search x.rux                   find the sites that change the asm bytes of x.rux when rewritten
#                                             (prints "L:N name text" of each, exit 0 when there are none)
# The lowering is checked by selfhost/check_rux.sh (tests/rux/opfix) and by the byte gate of each converted file.
import os, re, subprocess, sys, tempfile

BIN = {'Add': '+', 'Sub': '-', 'Mul': '*', 'Div': '/', 'Rem': '%', 'BitAnd': '&', 'BitOr': '|', 'BitXor': '^',
       'Shl': '<<', 'ShrU': '>>', 'ShrS': '>>s', 'CmpLt': '<', 'CmpLtU': '<u', 'CmpEq': '==',
       'MaskAnd': '&&', 'MaskOr': '||'}
CAST_LANE = {'"i64x1"': 'i64', '"u8x1"': 'u8', '"f64x1"': 'f64'}
OPRE = re.compile(r'op_([A-Za-z0-9_]+)\(')
COMPOUND = set('+-*/%&|^<>=!')


def skip_string(s, i):
    # s[i] is a double quote: index just after the closing quote
    j = i + 1
    while j < len(s) and s[j] != '"':
        j += 2 if s[j] == '\\' else 1
    return j + 1


def match_paren(s, k):
    # s[k] is '(': index of the matching ')'
    depth = 0
    i = k
    while i < len(s):
        c = s[i]
        if c == '"':
            i = skip_string(s, i)
            continue
        if c in '([{':
            depth += 1
        elif c in ')]}':
            depth -= 1
            if depth == 0:
                return i
        i += 1
    raise SystemExit('opfix: unbalanced parentheses in: ' + s[max(0, k - 40):k + 40])


def split_args(s):
    args, depth, cur, i = [], 0, [], 0
    while i < len(s):
        c = s[i]
        if c == '"':
            j = skip_string(s, i)
            cur.append(s[i:j]); i = j
            continue
        if c in '([{':
            depth += 1
        elif c in ')]}':
            depth -= 1
        if c == ',' and depth == 0:
            args.append(''.join(cur).strip()); cur = []
        else:
            cur.append(c)
        i += 1
    last = ''.join(cur).strip()
    if last or args:
        args.append(last)
    return args


def is_compound(x):
    # an operator expression at the top level of x (outside brackets and strings)
    depth, i = 0, 0
    while i < len(x):
        c = x[i]
        if c == '"':
            i = skip_string(x, i)
            continue
        if c in '([{':
            depth += 1
        elif c in ')]}':
            depth -= 1
        elif depth == 0 and c in COMPOUND:
            return True
        i += 1
    return False


def wrap(x):
    return '(' + x + ')' if is_compound(x) else x


def mapped(name, args):
    if name in BIN:
        return len(args) == 2
    if name == 'MaskNot':
        return len(args) == 1
    if name == 'Cast':
        return len(args) == 1 or (len(args) == 2 and args[0] in CAST_LANE)
    return False


def render(name, args):
    if name in BIN:
        return wrap(args[0]) + ' ' + BIN[name] + ' ' + wrap(args[1])
    if name == 'MaskNot':
        return '!' + wrap(args[0])
    if len(args) == 2:
        return CAST_LANE[args[0]] + '(' + args[1] + ')'
    return 'i64(' + args[0] + ')'


class Rewriter:
    # sites are numbered per line in source order (pre-order); keep is a set of (line, ordinal)
    def __init__(self, keep, line):
        self.keep, self.line, self.ord, self.sites = keep, line, 0, []

    def run(self, s):
        out, i, n = [], 0, len(s)
        while i < n:
            c = s[i]
            if c == '"':
                j = skip_string(s, i)
                out.append(s[i:j]); i = j
                continue
            if s.startswith('op_', i) and (i == 0 or not (s[i - 1].isalnum() or s[i - 1] == '_')):
                m = OPRE.match(s, i)
                if m:
                    self.ord += 1
                    sid = (self.line, self.ord)
                    name = m.group(1)
                    j = match_paren(s, m.end() - 1)
                    inner = self.run(s[m.end():j])
                    args = split_args(inner)
                    if name in BIN or name in ('MaskNot', 'Cast'):
                        self.sites.append((sid, name, s[i:j + 1]))
                    if mapped(name, args) and (name in BIN or name in ('MaskNot', 'Cast')) \
                            and sid not in self.keep:
                        out.append(render(name, args))
                    else:
                        out.append('op_' + name + '(' + inner + ')')
                    i = j + 1
                    continue
            out.append(c)
            i += 1
        return ''.join(out)


def code_split(line):
    # index of a `#` comment outside strings, or len(line)
    i = 0
    while i < len(line):
        if line[i] == '"':
            i = skip_string(line, i)
            continue
        if line[i] == '#':
            return i
        i += 1
    return len(line)


def rewrite_text(text, keep, sites_out=None):
    out, in_asm = [], False
    for ln, line in enumerate(text.split('\n'), 1):
        if in_asm:
            out.append(line)
            if line.rstrip() == '}':
                in_asm = False
            continue
        if line.startswith('asm {'):
            in_asm = True
            out.append(line)
            continue
        k = code_split(line)
        r = Rewriter(keep, ln)
        code = r.run(line[:k])
        if sites_out is not None:
            sites_out.extend((sid, name, txt, line.strip()) for sid, name, txt in r.sites)
        out.append(code + line[k:])
    return '\n'.join(out)


def gate_bytes(src_text, name, rux, asm, vfy):
    # sha256 of the asm bytes of a source (the .rl that vfy accepts), or None when it does not compile
    import hashlib
    with tempfile.TemporaryDirectory() as d:
        with open(os.path.join(d, name), 'w') as f:
            f.write(src_text)
        try:
            with open(os.path.join(d, name), 'rb') as fi:
                rul = subprocess.run([rux, name], stdin=fi, cwd=d, capture_output=True)
            if rul.returncode != 0:
                return None
            a = subprocess.run([asm], input=rul.stdout, capture_output=True)
            if a.returncode != 0:
                return None
            v = subprocess.run([vfy], input=a.stdout, capture_output=True)
            if v.returncode != 0:
                return None
            return hashlib.sha256(a.stdout).hexdigest()
        except OSError:
            return None


def search(path, rux, asm, vfy):
    text = open(path).read()
    name = os.path.basename(path)
    ref = gate_bytes(text, name, rux, asm, vfy)
    if ref is None:
        raise SystemExit('opfix: the source does not compile: ' + path)
    sites = []
    rewrite_text(text, set(), sites)
    allk = [sid for sid, _, _, _ in sites]
    everything = set(allk)

    def ok(rewritten):
        keep = everything - rewritten
        return gate_bytes(rewrite_text(text, keep), name, rux, asm, vfy) == ref

    culprits = []

    def find(group):
        if ok(set(group)):
            return
        if len(group) == 1:
            culprits.append(group[0]); return
        h = len(group) // 2
        find(group[:h]); find(group[h:])

    if not ok(everything):
        find(allk)
    info = {sid: (name_, txt, src) for sid, name_, txt, src in sites}
    for sid in culprits:
        print('%d:%d %s %s' % (sid[0], sid[1], info[sid][0], info[sid][1]), file=sys.stdout)
    return 0 if not culprits else 1


def main(argv):
    keep, mode, path = set(), 'rewrite', None
    i = 0
    while i < len(argv):
        a = argv[i]
        if a == '--keep':
            l, o = argv[i + 1].split(':'); keep.add((int(l), int(o))); i += 2; continue
        if a == '--search':
            mode, path = 'search', argv[i + 1]; i += 2; continue
        raise SystemExit('opfix: unknown argument ' + a)
    if mode == 'search':
        b = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'build')
        return search(path, os.path.join(b, 'rux'), os.path.join(b, 'asm'), os.path.join(b, 'vfy'))
    sys.stdout.write(rewrite_text(sys.stdin.read(), keep))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
