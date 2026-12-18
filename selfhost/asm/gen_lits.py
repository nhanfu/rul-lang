# selfhost/asm/gen_lits.py BODY DATA: replace each `@"text"` in the joined parts (file BODY, in
# place) with `K_Ln.off, K_Ln.len` and write the strings as data lines of segment 0 to DATA.
# In text, \n, \t, \xHH, \" and \\ are escapes.
import re, sys

body = open(sys.argv[1]).read()
strs = {}

def unesc(t):
    def one(m):
        g = m.group(1)
        if len(g) == 3:
            return chr(int(g[1:], 16))
        return {'n': '\n', 't': '\t'}.get(g, g)
    return re.sub(r'\\(x[0-9a-fA-F]{2}|.)', one, t)

def esc(bs):
    o = ''
    for c in bs:
        if 32 <= c < 127 and chr(c) not in '"\\':
            o += chr(c)
        else:
            o += '\\x%02x' % c
    return o

def lit(m):
    t = unesc(m.group(1))
    if t not in strs:
        strs[t] = 'K_L%d' % len(strs)
    k = strs[t]
    return '%s.off, %s.len' % (k, k)

body = re.sub(r'@"((?:[^"\\]|\\.)*)"', lit, body)
open(sys.argv[1], 'w').write(body)
with open(sys.argv[2], 'w') as f:
    for t, k in strs.items():
        f.write('  %s = "%s"\n' % (k, esc(t.encode('latin-1'))))
