# selfhost/tools/rul2rux/gen.py: join the parts of rul2rux (and, before the cut-over, of the Rux compiler) into one .rul file.
# Usage: python3 selfhost/tools/rul2rux/gen.py selfhost/tools/rul2rux selfhost/tools/rul2rux/rul2rux.rul r2
#
# Same approach as selfhost/cli/gen.py. Shorthand in the parts:
#   `@"text"`                        the operands `K_Sn.off, K_Sn.len` of a string in `data seg 0`
#   `local %x = N`                   gets `%x = 0` after it (the verifier wants every local written)
#   `Func rx::name  # (arity)`       gets its export / func_sig / func_region_effect lines
#   `$x = Gget G_X`, `Gset G_X v`    a global (region 3)
#   `$x = Ast n F`, `Aset n F v`     word F of AST node n (region 5, 8 words per node)
#   `$x = Tkf t F`, `Tkset t F v`    word F of token t (region 4, 4 words per token)
#   `$x = Var r F`, `Varset r F v`   rows of the other tables: Fnt (7), Reg (8), Frm (11), Arg (10)
#   `$x = Byte i`                    source byte i as an i64
# The generated file is checked in, so a bootstrap needs neither this script nor Python.
import glob, os, re, sys

D = os.path.abspath(sys.argv[1]) if len(sys.argv) > 1 else os.path.dirname(os.path.abspath(__file__))
OUT = os.path.abspath(sys.argv[2]) if len(sys.argv) > 2 else os.path.join(D, '..', 'rux.rul')
PREFIX = sys.argv[3] if len(sys.argv) > 3 else 'rx'
parts = sorted(glob.glob(os.path.join(D, '[1-9]_*.rul')))
body = ''.join(open(p).read() for p in parts)
body = re.sub(r'^(local (%[a-z0-9_]+) = [0-9]+)$', r'\1\n\2 = 0', body, flags=re.M)

TABLES = {'Ast': (5, 3), 'Tkf': (4, 2), 'Var': (6, 3), 'Fnt': (7, 4), 'Reg': (8, 3),
          'Arg': (10, 2), 'Frm': (11, 2), 'Cst': (9, 1)}
cnt = [0]

def fresh():
    cnt[0] += 1
    return '$_g%d' % cnt[0]

def index_lines(slot, shift, row, field):
    out = []
    ix = row
    if shift:
        ix = fresh()
        out.append('%s = Shl %s %d' % (ix, row, shift))
    if field != '0':
        j = fresh()
        out.append('%s = Add %s %s' % (j, ix, field))
        ix = j
    return out, ix

def expand(m):
    ind, dst, op, args = m.group(1), m.group(2), m.group(3), m.group(4).split()
    if op == 'Gget':
        return '%s%s = RegionLoad i64x1 3 %s' % (ind, dst, args[0])
    if op == 'Byte':
        t = fresh()
        return '%s%s = RegionLoad u8x1 0 %s\n%s%s = Cast %s' % (ind, t, args[0], ind, dst, t)
    slot, shift = TABLES[op]
    lines, ix = index_lines(slot, shift, args[0], args[1])
    lines.append('%s = RegionLoad i64x1 %d %s' % (dst, slot, ix))
    return '\n'.join(ind + l for l in lines)

def expand_set(m):
    ind, op, args = m.group(1), m.group(2), m.group(3).split()
    if op == 'Gset':
        return '%sRegionStore i64x1 3 %s %s' % (ind, args[0], args[1])
    slot, shift = TABLES[{'Aset': 'Ast', 'Tkset': 'Tkf', 'Varset': 'Var', 'Fntset': 'Fnt',
                          'Regset': 'Reg', 'Argset': 'Arg', 'Frmset': 'Frm', 'Cstset': 'Cst'}[op]]
    lines, ix = index_lines(slot, shift, args[0], args[1])
    lines.append('RegionStore i64x1 %d %s %s' % (slot, ix, args[2]))
    return '\n'.join(ind + l for l in lines)

body = re.sub(r'^([ \t]*)(\S+) = (Gget|Byte|Ast|Tkf|Var|Fnt|Reg|Arg|Frm|Cst) (.*)$', expand, body, flags=re.M)
body = re.sub(r'^([ \t]*)(Gset|Aset|Tkset|Varset|Fntset|Regset|Argset|Frmset|Cstset) (.*)$', expand_set, body, flags=re.M)

def uniquify(text):
    out = []
    ver = {}
    cur = {}
    name_re = re.compile(r'[$%][A-Za-z_][A-Za-z0-9_]*')
    for line in text.split('\n'):
        if re.match(r'^(\$\w+ = )?Func ', line):
            ver, cur = {}, {}
            out.append(line)
            continue
        code, hash_, comment = line.partition('#')
        m = re.match(r'^(\s*)(\$[A-Za-z_]\w*) = (.*)$', code)
        d = re.match(r'^(\s*)local (%[A-Za-z_]\w*) = (.*)$', code)
        defname = None
        if m and m.group(2) != '$_':
            defname, head, rest = m.group(2), m.group(1) + '{D} = ', m.group(3)
        elif d:
            defname, head, rest = d.group(2), d.group(1) + 'local {D} = ', d.group(3)
        else:
            head, rest = None, code
        def sub(mm):
            n = mm.group(0)
            return cur.get(n, n)
        if head is not None:
            rest = name_re.sub(sub, rest)
            ver[defname] = ver.get(defname, 0) + 1
            newn = defname if ver[defname] == 1 else '%s__%d' % (defname, ver[defname])
            cur[defname] = newn
            out.append(head.replace('{D}', newn) + rest + hash_ + comment)
        else:
            out.append(name_re.sub(sub, rest) + hash_ + comment)
    return '\n'.join(out)

def esc(bs):
    o = ''
    for c in bs:
        if 32 <= c < 127 and chr(c) not in '"\\':
            o += chr(c)
        else:
            o += '\\x%02x' % c
    return o

def unesc(t):
    def one(m):
        g = m.group(1)
        if len(g) == 3:
            return chr(int(g[1:], 16))
        return {'n': '\n', 't': '\t'}.get(g, g)
    return re.sub(r'\\(x[0-9a-fA-F]{2}|.)', one, t)

strs = {}
def lit(m):
    t = unesc(m.group(1))
    if t not in strs:
        strs[t] = 'K_S%d' % len(strs)
    k = strs[t]
    return '%s.off, %s.len' % (k, k)
body = re.sub(r'@"((?:[^"\\]|\\.)*)"', lit, body)
body = uniquify(body)

def assign_slots(text):
    out = []
    nxt = 0
    for line in text.split('\n'):
        m = re.match(r'^(?:\$\w+ = )?Func \S+(?:\s+#\s*\((\d+)\))?\s*$', line)
        if m:
            nxt = int(m.group(1) or 0)
        else:
            d = re.match(r'^local (%\w+) = \d+$', line)
            if d:
                line = 'local %s = %d' % (d.group(1), nxt)
                nxt += 1
                if nxt > 64:
                    raise SystemExit('more than 64 locals: ' + line)
        out.append(line)
    return '\n'.join(out)

body = assign_slots(body)

data = ['  %s = "%s"' % (k, esc(t.encode('utf-8'))) for t, k in strs.items()]

head = open(os.path.join(D, '0_head.rul')).read()
tk = dict((m.group(1), int(m.group(2))) for m in re.finditer(r'^const T_(\w+) = (\d+)$', head, re.M))
if 'const T_EOF' in head:
    PUNCT = ['<<=:SHLEQ', '>>=:SHREQ', '->:ARROW', '=>:FATARROW', '==:EQ', '!=:NE', '<=:LE', '>=:GE', '<<:SHL',
             '>>:SHR', '&&:ANDAND', '||:OROR', '+=:PLUSEQ', '-=:MINUSEQ', '*=:STAREQ', '/=:SLASHEQ',
             '%=:PERCENTEQ', '&=:AMPEQ', '|=:PIPEEQ', '^=:CARETEQ', '..:DOTDOT', ':::COLONCOLON', '::COLON',
             '{:LBRACE', '}:RBRACE', '(:LPAREN', '):RPAREN', '[:LBRACK', ']:RBRACK', ',:COMMA', ';:SEMI',
             '@:AT', '.:DOT', '=:ASSIGN', '+:PLUS', '-:MINUS', '*:STAR', '/:SLASH', '%:PERCENT', '&:AMP',
             '|:PIPE', '^:CARET', '<:LT', '>:GT', '!:BANG']
    pb = b''
    for e in PUNCT:
        txt, name = e.rsplit(':', 1)
        pb += txt.encode().ljust(3, b'\0') + bytes([tk[name], len(txt)])
    data.append('  K_PUNCT = "%s"' % esc(pb))
    head += '\nconst NPUNCT = %d\n' % len(PUNCT)
nslots = int(re.search(r'^const NREGIONS = (\d+)$', head, re.M).group(1))
slots = ','.join(str(i) for i in range(nslots))
fns = []
for fid, m in enumerate(re.finditer(r'^(?:\$entry = )?Func (' + PREFIX + r'::\w+)(?:\s+#\s*\((\d+)\))?\s*$', body, re.M)):
    name, ar = m.group(1), int(m.group(2) or 0)
    hi = '0' if ar == 0 else ','.join(['i64'] * ar)
    fns.append('export func %s %d' % (name, fid))
    fns.append('proof auto rule=func_sig target=%s lo=%d hi=%s witness=i64' % (name, ar, hi))
    fns.append('func_region_effect func=%s slots=%s pre=owned post=owned' % (name, slots))

out = head
out += '\n# ---------------------------------------------------------------- constant data\n\n'
out += 'data seg 0 {\n' + '\n'.join(data) + '\n}\n'
out += '\n# ---------------------------------------------------------------- function table\n\n'
out += '\n'.join(fns) + '\n\n' + body
open(OUT, 'w').write(out)
