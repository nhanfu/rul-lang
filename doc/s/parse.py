#!/usr/bin/env python3
"""Reads a .spec file into an AST (nested lists) and prints it. Grammar: LANGUAGE.md (S v2)."""
import re, sys

TOK = re.compile(r'\s*(?:(\d[\d_]*(?:\.\d\d(?!\d))?)|([A-Za-z_]\w*)|(->|==|!=|<=|>=|[-+*/%<>=.,:()\[\]|?&]))')
PREC = {'or': 1, 'and': 2, '==': 4, '!=': 4, '<': 4, '<=': 4, '>': 4, '>=': 4, 'in': 4, '&': 5,
        '+': 6, '-': 6, '*': 7, '/': 7, '%': 7}

def text_end(t, p):
    """t[p] is a quote: the index after the closing quote, or None. A backslash escapes the next
    character; a { } part may hold quotes of its own."""
    i = p + 1
    while i < len(t):
        c = t[i]
        if c == '\\': i += 2
        elif c == '"': return i + 1
        elif c == '{':
            i = brace_end(t, i)
            if i is None: return None
        else: i += 1
    return None

def brace_end(t, p):
    """t[p] is {: the index after the matching }, or None."""
    depth, i = 0, p
    while i < len(t):
        c = t[i]
        if c == '"':
            i = text_end(t, i)
            if i is None: return None
            continue
        if c == '{': depth += 1
        elif c == '}':
            depth -= 1
            if depth == 0: return i + 1
        i += 1
    return None

class Line:
    def __init__(s, text, n):
        s.n, s.i, s.t = n, 0, []
        p, text = 0, text.rstrip()
        while p < len(text):
            while p < len(text) and text[p] == ' ': p += 1
            if p < len(text) and text[p] == '"':
                q = text_end(text, p)
                if q is None: s.fail('bad character "')
                s.parts(text[p:q]); s.t.append(text[p:q]); p = q
                continue
            m = TOK.match(text, p)
            if not m: s.fail('bad character ' + text[p:].strip()[:1])
            s.t.append(m.group(m.lastindex)); p = m.end()
    def parts(s, tok):
        """the { } parts of a text token must be expressions"""
        i = 1
        while i < len(tok) - 1:
            if tok[i] == '\\': i += 2
            elif tok[i] == '{':
                j = brace_end(tok, i)
                sub = Line(tok[i + 1:j - 1], s.n)
                sub.expr(); sub.end()
                i = j
            else: i += 1
    def fail(s, why): raise SyntaxError(f'line {s.n}: {why}')
    def peek(s): return s.t[s.i] if s.i < len(s.t) else None
    def next(s, want=None):
        x = s.peek()
        if x is None or (want and x != want): s.fail(f'expected {want or "more"}, got {x}')
        s.i += 1; return x
    def take(s, w):
        if s.peek() == w: s.i += 1; return True
        return False
    def name(s):
        x = s.next()
        if not re.match(r'[A-Za-z_]', x): s.fail('expected a name, got ' + x)
        return x
    def many(s, f):
        out = [f()]
        while s.take(','): out.append(f())
        return out
    def end(s):
        if s.peek() is not None: s.fail('extra ' + s.peek())

    def expr(s, low=0):
        left = s.unary()
        while s.peek() in PREC and PREC[s.peek()] > low:
            op = s.next(); left = [op, left, s.expr(PREC[op])]
        return left
    def unary(s):
        x = s.peek()
        if x in ('not', 'old'): s.next(); return [x, s.unary() if x == 'old' else s.expr(3)]
        if x in ('any', 'all') and s.i + 2 < len(s.t) and s.t[s.i + 2] == 'in':
            s.next(); v = s.name(); s.next('in'); src = s.expr(4); s.next(':'); return [x, v, src, s.expr()]
        if x == 'sum':
            s.next(); body = s.expr(); s.next('for'); v = s.name(); s.next('in')
            return ['sum', body, v, s.expr(4)]            # a comparison after it compares the sum
        if x == 'ai':
            s.next(); text = s.next(); return ['ai', text, s.many(s.expr) if s.take('using') else []]
        if x == '(': s.next(); e = s.expr(); s.next(')'); return s.postfix(e)
        if x == 'first' and s.i + 2 < len(s.t) and s.t[s.i + 2] == 'in':
            s.next(); return ['first', *s.clause()]
        if x == '[':
            s.next()
            if s.peek() == ']': s.next(); return ['list']
            head = s.expr()
            if s.take('for'):
                clauses = [s.clause()]
                while s.take('for'): clauses.append(s.clause())
                s.next(']'); return ['comp', head, *clauses]
            items = [head]
            while s.take(','): items.append(s.expr())
            s.next(']'); return ['list', *items]
        if x in ('map', 'list') and s.i + 1 < len(s.t) and s.t[s.i + 1] == 'of': return ['new', s.base_type()]
        x = s.next()
        if not re.match(r'["\w]', x): s.fail('unexpected ' + x)
        return s.postfix(x)
    def clause(s):
        """x in xs where c, after a for or a first"""
        v = s.name(); s.next('in'); src = s.expr(4)
        return [v, src, s.expr() if s.take('where') else None]
    def suffixed(s, node):
        """a statement done for each x of the clause after it"""
        return ['each', node, s.clause()] if s.take('for') else node
    def postfix(s, e):
        while True:
            if s.take('.'): e = ['.', e, s.name()]
            elif s.take('('):
                args = [] if s.peek() == ')' else s.many(s.expr); s.next(')'); e = ['call', e, *args]
            elif s.take('['): i = s.expr(); s.next(']'); e = ['index', e, i]
            else: return e

    def type(s):
        t = s.base_type()
        if s.take('max'): t = ['max', t, s.next()]
        return t
    def base_type(s):
        if s.take('list'): s.next('of'); return ['list', s.type()]
        if s.take('map'): s.next('of'); k = s.type(); s.next('to'); return ['map', k, s.type()]
        t = s.name()
        if s.take('?'): return ['maybe', t]
        return t

def strip_comment(line):
    """the line without its # comment (a # inside a text is not a comment)"""
    i = 0
    while i < len(line):
        if line[i] == '"':
            i = text_end(line, i)
            if i is None: return line
        elif line[i] == '#': return line[:i]
        else: i += 1
    return line

def tree(path):
    root = []; stack = [(-1, root)]
    for n, raw in enumerate(open(path), 1):
        body = strip_comment(raw).rstrip()
        if not body: continue
        ind = len(body) - len(body.lstrip())
        while stack[-1][0] >= ind: stack.pop()
        node = [body.strip(), n, []]; stack[-1][1].append(node); stack.append((ind, node[2]))
    return root

STATEMENTS = set('let set increase decrease add remove while stop skip for if else match case require reject try return ai changes note hint tune ensure with example keeps when into'.split())

def node(text, n, kids, inside):
    word = text.split()[0]
    if word in ('example', 'keeps'): return [word, text[len(word):].strip()]
    if inside == 'limits':
        m = re.match(r'(?:default (text|list|map)|([\w.]+)) max ([\d_]+)( bytes)?$', text) or Line('', n).fail('bad limit')
        return ['limit', m[1] or m[2], m[3]]
    if word == 'endpoint':
        m = re.match(r'endpoint (\w+) (\S+) runs (.+)', text) or Line('', n).fail('bad endpoint')
        ln = Line(m[3], n); call = ln.expr(); ln.end(); return ['endpoint', m[1], m[2], call]
    s = Line(text, n)
    sub = lambda ctx: [node(*k, ctx) for k in kids]
    def params():
        s.next('('); ps = [] if s.peek() == ')' else s.many(lambda: [s.name(), s.next(':') and s.type()]); s.next(')'); return ps
    if inside == 'record' and word == 'invariant':
        s.next(); out = ['invariant', s.expr()]; s.end(); return out
    if inside == 'record':
        f = ['field', s.name()]; s.next(':'); f.append(s.type()); f.append(s.expr() if s.take('check') else None)
        s.end(); return f
    if inside == 'variant':
        pass
    if inside == 'body' and word not in STATEMENTS:
        e = s.expr(); out = s.suffixed(['call', e]); s.end(); return out
    s.next()
    if word == 'public': return ['public', node(text[7:], n, kids, inside)]
    if word == 'type':
        name = s.name(); s.next('=')
        if s.take('record'): s.end(); return ['record', name, sub('record')]
        def variant():
            v = s.name(); return [v, params() if s.peek() == '(' else []]
        out = ['variants', name, variant()]
        while s.take('|'): out.append(variant())
        s.end(); return out
    if word == 'use': out = [word, s.name(), s.next() if s.take('from') else None]
    elif word == 'record': out = [word, s.name(), sub('record')]
    elif word == 'action':
        name, ps = s.name(), params(); ret = s.type() if s.take('->') else None; out = [word, name, ps, ret, sub('body')]
    elif word == 'function':
        name, ps = s.name(), params(); s.next('->'); ret = s.type(); rz = s.many(s.name) if s.take('raises') else []
        out = [word, name, ps, ret, sub('body'), rz]
    elif word == 'rewrite': out = [word, s.name(), sub('rewrite')]
    elif word == 'role': out = [word, s.name()]
    elif word == 'allow':
        who = s.name(); s.next('to'); what = s.name(); out = [word, who, what, s.expr() if s.take('if') else None]
    elif word == 'every':
        out = [word, s.name(), s.name() if s.take('changing') else None, sub('every')]
    elif word == 'with' and inside == 'every': out = [word, s.expr()]
    elif word in ('when', 'into') and inside == 'rewrite': out = [word, s.expr()]
    elif word in ('note', 'hint', 'tune'): out = [word, s.next()]
    elif word == 'changes': out = [word, *s.many(s.expr)]
    elif word == 'ensure': out = [word, s.expr(), s.name() if s.take('else') else None]
    elif word == 'return': out = [word, s.expr()]
    elif word == 'const': name = s.name(); s.next('='); out = [word, name, s.expr()]
    elif word == 'extern':
        s.next('function'); name, ps = s.name(), params(); s.next('->'); out = [word, name, ps, s.type(), sub('extern')]
        if [k[0] for k in out[4]].count('from') != 1: s.fail('an extern function needs one from line')
    elif inside == 'extern':
        if word == 'from':
            kind = s.name()
            if kind not in ('c', 'process', 'rux'): s.fail('from needs c, process or rux')
            out = [word, kind, s.next()]
            if not out[2].startswith('"'): s.fail('expected a quoted name')
        elif word == 'reject': out = [word, s.name()]
        elif word == 'timeout': out = [word, s.next(), s.name()]
        elif word == 'ensure': out = [word, s.expr()]
        else: s.fail('an extern function takes only from, reject, timeout and ensure')
    elif word in ('main', 'limits'): out = [word, sub('body' if word == 'main' else 'limits')]
    elif word == 'let':
        name = s.name(); s.next('='); other = None
        if s.take('try'):                              # let x = try call: the else lines follow it
            value = ['try', s.expr()]; other = sub('body')
        else: value = s.expr()
        if s.take('else'): other = sub('body') if s.peek() is None else [node(' '.join(s.t[s.i:]), n, [], 'body')]; s.i = len(s.t)
        out = [word, name, value, other]
    elif word == 'add':
        x = s.expr(); s.next('to'); place = s.expr(); out = s.suffixed([word, x, place, s.expr() if s.take('at') else None])
    elif word == 'remove': x = s.expr(); s.next('from'); out = s.suffixed([word, x, s.expr()])
    elif word == 'while': out = [word, s.expr(), sub('body')]
    elif word in ('stop', 'skip'): out = [word]
    elif word == 'match': out = [word, s.expr(), sub('arms')] if inside != 'rewrite' else ['match', s.name(), s.next('=') and s.expr()]
    elif word == 'case' and inside == 'arms':
        v = s.name(); names = []
        if s.take('('): names = s.many(s.name); s.next(')')
        out = [word, v, names, sub('body')]
    elif word == 'try': out = s.suffixed([word, s.expr()])
    elif word == 'reject' and s.i == len(s.t) - 1: out = [word, s.name(), None]
    elif word == 'require': out = [word, s.expr(), s.name() if s.take('else') else None]
    elif word == 'reject': name = s.name(); s.next('if'); out = [word, name, s.expr()]
    elif word == 'set': place = s.expr(3 + 1); s.next('='); out = [word, place, s.expr()]
    elif word in ('increase', 'decrease'): place = s.expr(); s.next('by'); out = [word, place, s.expr()]
    elif word == 'for':
        s.next('each'); v = s.name(); s.next('in')
        par = s.t[-2:] == ['in', 'parallel']
        if par: del s.t[-2:]
        src = s.expr(4)
        where = s.expr() if s.take('where') else None
        out = ['for', v, src, where, par, sub('body')]
    elif word == 'if': out = [word, s.expr(), sub('body')]
    elif word == 'else':
        if s.peek() == 'if':                          # "else if c": its own node, between the if and the else
            s.next(); cond = s.expr(); s.end(); return ['elif', cond, sub('body')]
        if s.peek() is None: out = [word, None, sub('body')]
        elif s.peek() == 'io': out = [word, None, [['call', s.expr()]]]
        else: out = [word, s.name(), sub('body')]
    elif word == 'ai':
        s.next('do'); out = ['ai_do', s.next(), [], []]
        if s.take('using'): out[2] = s.many(s.expr)
        if s.take('changes'): out[3] = s.many(s.expr)
        out.append(sub('body'))
    else: s.fail('unknown keyword ' + word)
    s.end()
    return out

show = '-v' in sys.argv
for path in [a for a in sys.argv[1:] if a != '-v']:
    ast = [node(*k, 'top') for k in tree(path)]
    def count(x): return 1 + sum(count(c) for c in x if isinstance(c, list)) if isinstance(x, list) else 0
    print(f'{path}: ok, {len(ast)} top items, {sum(map(count, ast))} nodes')
    if show:
        for item in ast: print(item)
