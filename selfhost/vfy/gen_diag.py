# selfhost/vfy/gen_diag.py: turn diag.txt into the Rul functions vf::dgk_<n> (one per case) and the
# dispatcher vf::dg_kind (see the header of diag.txt for the line forms).
import os, re

D = os.path.dirname(os.path.abspath(__file__))


def text(t):
    t = t.replace('"', '\\"')
    return re.sub(r'\{([1-8])\}', r'\\\1', t)


def case(n, kind, code, lines):
    loc, out = [], []
    for l in lines:
        if l.startswith('|'):
            r = l[1:].lstrip(' ')
            ind = l[1:][:len(l[1:]) - len(r)]
            if r.startswith('local '):
                loc.append(r)
            else:
                out.append(l[2:] if l.startswith('| ') else r)
            continue
        w = l.split(' ', 1)
        c, rest = w[0], (w[1] if len(w) > 1 else '')
        if c in ('E', 'A', 'H', 'F'):
            out.append('_ = Call vf::dg_t(@"%s")' % text(rest))
        elif c in ('EN', 'AN'):
            out.append('_ = Call vf::dg_null()')
        elif c == 'sf':
            k, f = rest.split()
            out.append('_ = Call vf::dg_sf(%s, @"%s: ")' % (k, f))
        elif c in ('st', 'sr', 'sp', 'sn'):
            out.append('_ = Call vf::dg_%s(%s)' % (c, rest))
        elif c == 'set':
            a = rest.split(' ', 2)
            if a[2].startswith('@"'):
                out.append('_ = Call vf::dg_set(%s, %s, %s)' % (a[0], a[1], a[2]))
            else:
                x, y = a[2].split()
                out.append('_ = Call vf::dg_set(%s, %s, %s, %s)' % (a[0], a[1], x, y))
        elif c == 'fid':
            k, mx = rest.split()
            out.append('$dgf_%s = Call vf::dg_sv(%s)' % (k, k))
            out.append('_ = Call vf::dg_fid($dgf_%s, %s)' % (k, mx))
        else:
            raise SystemExit('diag.txt: bad line %r' % l)
    f = ['Func vf::dgk_%d  # (0)' % n] + loc
    f += ['$dgk_is = Call vf::dg_kis(@"%s")' % kind, '$dgk_no = CmpEq $dgk_is 0', 'If $dgk_no',
          '  Return 0', 'End', '_ = Call vf::dg_t(@"%s")' % code]
    return '\n'.join(f + out + ['End 1', ''])


def gen():
    cases, cur = [], None
    for l in open(os.path.join(D, 'diag.txt')).read().split('\n'):
        if l.startswith('#') or not l.strip():
            continue
        if l.startswith('@'):
            kind, code = l[1:].split()
            cur = (kind, code, [])
            cases.append(cur)
        else:
            cur[2].append(l)
    out = [case(i, *c) for i, c in enumerate(cases)]
    d = ['Func vf::dg_kind  # (0)']
    for i in range(len(cases)):
        d += ['$m%d = Call vf::dgk_%d()' % (i, i), '$h%d = CmpEq $m%d 1' % (i, i), 'If $h%d' % i, '  Return 1', 'End']
    d.append('End 0\n')
    return '\n'.join(out) + '\n'.join(d)
