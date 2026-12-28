#!/usr/bin/env python3
# rux/tests/convert_exit.py: step S5 of doc/design/rux-test.md, run once and removed with S7.
# A case of rux/tests/rux that only compares the exit code of the program (key `exit`, an empty `stdout` section)
# and whose main is `sys_exit(E) return K` gets a test `test "NAME" { expect_eq(E, CODE) }` (with @proved when the
# case had `proved`), and the case loses `exit`, `proved` and `stdout` (it goes away when nothing is left).
# main stays: these programs are also programs of tools/crosskernel/agreement.txt (rux --oblig needs an entry) and
# of check_arena.sh, check_proof.sh and check_depth.sh, and their `rul` sections pin the output of the whole program.
# Every other such case stays as it is: a test whose code is a trap (63, 70 to 78), a main with more than one
# statement (a test would only repeat it), and a program that reads its arguments (in a test, sys_argv(0) is the
# test number).
# Usage: convert_exit.py DIR [--list] [NAME...]
import os, re, sys

TRAP = {63} | set(range(70, 79))


def block(t):
    i = t.rfind('\n# case\n')
    if i < 0:
        return None
    return i + 1, t[i + 1:].rstrip('\n').split('\n')


def scan_close(s, j, op, cl):
    # index after the bracket that closes s[j] (s[j] == op), skipping strings and # comments
    d = 0
    n = len(s)
    while j < n:
        c = s[j]
        if c == '"':
            j += 1
            while j < n and s[j] != '"':
                if s[j] == '\\':
                    j += 1
                j += 1
        elif c == "'":
            k = j + 1
            if k < n and s[k] == '\\':
                k += 1
            if k + 1 < n and s[k + 1] == "'":
                j = k + 1
        elif c == '#':
            while j < n and s[j] != '\n':
                j += 1
            continue
        elif c == op:
            d += 1
        elif c == cl:
            d -= 1
            if d == 0:
                return j + 1
        j += 1
    return -1


def has_return(body):
    s = re.sub(r'"(\\.|[^"\\])*"', '""', body)
    s = re.sub(r'#[^\n]*', '', s)
    return re.search(r'\breturn\b', s) is not None


def plan(name, t):
    b = block(t)
    if b is None:
        return None
    at, lines = b
    if lines[-1] != '# --- stdout':
        return None
    ex = [l for l in lines if l.startswith('# exit: ')]
    if len(ex) != 1:
        return None
    code = int(ex[0][8:])
    proved = '# proved' in lines
    golden = any(l == '# --- rul' for l in lines)
    others = [l for l in lines[1:] if l not in ('# proved', ex[0], '# --- stdout')]
    if not golden and others:
        return None
    src = t[:at]
    # the test runner gives the test number as the first argument: a program that reads its arguments stays a case
    if re.search(r'\bsys_arg(c|v)\b', src):
        return None
    m = re.search(r'(?m)^entry fn main\(\) -> i64 \{', src)
    if m is None:
        return None
    o = m.end() - 1
    c = scan_close(src, o, '{', '}')
    body = src[o + 1:c - 1]
    stem = name[:-4]
    # the last statement `return N`
    mr = re.search(r'\n(\s*)return (-?\d+)\s*$', body)
    rest = body[:mr.start()] if mr else body
    mx = re.fullmatch(r'\s*sys_exit\((.*)\)\s*', rest, re.S)
    simple = None
    if mx and scan_close('(' + mx.group(1) + ')', 0, '(', ')') == len(mx.group(1)) + 2 and '\n' not in mx.group(1):
        simple = mx.group(1).strip()
    attrs = ' @proved' if proved else ''
    if simple is None or code in TRAP:
        return ('keep', code, proved, None, None)
    tb = 'test "%s"%s {\n  expect_eq(%s, %d)\n}' % (stem, attrs, simple, code)
    # main stays as it is; the case loses `exit`, `proved` (now @proved on the test) and the empty `stdout`,
    # and goes away when nothing is left in it
    nl = [l for l in lines[:-1] if l != ex[0] and l != '# proved']
    out = src.rstrip('\n') + '\n\n' + tb + '\n'
    if len(nl) > 1:
        out += '\n' + '\n'.join(nl) + '\n'
    return ('golden' if golden else 'eq', code, proved, out, tb)


def main():
    d = sys.argv[1]
    lst = '--list' in sys.argv
    names = [a for a in sys.argv[2:] if not a.startswith('--')]
    if not names:
        names = sorted(f for f in os.listdir(d) if f.endswith('.rux'))
    else:
        names = [n if n.endswith('.rux') else n + '.rux' for n in names]
    count = {}
    for n in names:
        p = os.path.join(d, n)
        t = open(p, 'rb').read().decode('utf-8', 'surrogateescape')
        r = plan(n, t)
        if r is None:
            continue
        form = r[0]
        count[form] = count.get(form, 0) + 1
        if lst:
            print(form, r[1], int(r[2]), n)
            continue
        if r[3] is not None:
            open(p, 'wb').write(r[3].encode('utf-8', 'surrogateescape'))
    print(' '.join('%s=%d' % kv for kv in sorted(count.items())), 'total=%d' % sum(count.values()), file=sys.stderr)


if __name__ == '__main__':
    main()
