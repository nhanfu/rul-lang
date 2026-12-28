#!/usr/bin/env python3
"""rux/tests/convert_cases.py DIR NAME... : turn tests of check_rux.sh into cases of `rul test` (doc/design/rux-test.md,
section 6.2 and steps S3, S4). For each NAME, the files beside DIR/NAME.rux become a `# case` block at the end of
NAME.rux and are removed; a hand-written source (NAME.hand, or NAME.rul when NAME.hand is empty) is kept as
NAME.hand.rul. --check: write nothing, only extract the block again from the text it would write and compare it
with the files, byte for byte. This script is a tool of the migration and goes away with check_rux.sh (step S7)."""
import hashlib
import os
import sys

FLAGS = [('err', 'refuse'), ('nocheck', 'nocheck'), ('verr', 'verify-refuse'), ('proved', 'proved'), ('module', 'module')]
SECTIONS = ['ast', 'rul', 'absent', 'in', 'out', 'err', 'warn']
SECNAME = {'ast': 'ast', 'rul': 'rul', 'absent': 'absent', 'in': 'stdin', 'out': 'stdout', 'err': 'stderr', 'warn': 'warnings'}


def read(p):
    with open(p, 'rb') as f:
        return f.read()


def block(d, n):
    """the block for the test n of directory d, the hand source (name, bytes) or None, the files it replaces"""
    has = lambda e: os.path.exists(os.path.join(d, '%s.%s' % (n, e)))
    get = lambda e: read(os.path.join(d, '%s.%s' % (n, e)))
    used = []
    lines = [b'# case']
    for e, key in FLAGS:
        if has(e) and e != 'err':
            lines.append(b'# ' + key.encode())
            used.append(e)
        if e == 'err' and has('err'):
            lines.append(b'# refuse')
    out = get('out') if has('out') else None
    if out and not out.endswith(b'\n'):
        lines.append(b'# noeol')
    if has('verr') and has('err'):
        raise SystemExit('%s: both .err and .verr' % n)
    def value(key, data):
        if b'\n' in data.rstrip(b'\n'):
            raise SystemExit('%s: the value of %s has more than one line' % (n, key))
        lines.append(b'# ' + key.encode() + b': ' + data.rstrip(b'\n'))
    if has('args'):
        value('args', get('args')); used.append('args')
    if has('code'):
        value('exit', get('code')); used.append('code')
    hand = None
    if has('hand'):
        h = get('hand')
        src = h if h else get('rul')
        hand = ('%s.hand.rul' % n, src)
        value('hand', hand[0].encode()); used.append('hand')
        if has('rul'):
            used.append('rul')
        if has('rl'):
            used.append('rl')
    if has('link'):
        l = get('link').split(b'\n')
        value('link', l[0]); value('link-output', l[1]); used.append('link')
    if has('runargs'):
        l = get('runargs').split(b'\n')
        value('run-dir', l[0]); value('run-args', l[1]); used.append('runargs')
    if has('gold'):
        value('gold', get('gold')); used.append('gold')
    if has('conv'):
        value('conv', get('conv')); used.append('conv')
    if has('rl') and not has('hand'):
        value('rl-sha256', hashlib.sha256(get('rl')).hexdigest().encode()); used.append('rl')
    for e in SECTIONS:
        if e == 'rul' and has('hand'):
            continue
        if e == 'err' and has('verr'):
            data = get('verr')
            used.append('verr')
        elif has(e):
            data = get(e)
            if e not in used:
                used.append(e)
        else:
            continue
        lines.append(b'# --- ' + SECNAME[e].encode())
        if data:
            body = data[:-1] if data.endswith(b'\n') else data
            for ln in body.split(b'\n'):
                lines.append(b'# ' + ln if ln else b'#')
    for e in ('err', 'nocheck', 'proved', 'module'):
        if has(e) and e not in used:
            used.append(e)
    known = {'rux', 'ast', 'rul', 'rl', 'hand', 'err', 'nocheck', 'verr', 'out', 'in', 'code', 'proved', 'absent',
             'runargs', 'conv', 'gold', 'link', 'module', 'args', 'warn'}
    for f in os.listdir(d):
        if f.startswith(n + '.') and f[len(n) + 1:] not in known and not f.endswith('.hand.rul'):
            raise SystemExit('%s: a file this script does not know: %s' % (n, f))
    return b'\n'.join(lines) + b'\n', hand, used


def extract(text):
    """the keys and sections of a block, as check_rux.sh files (the inverse of block, for --check)"""
    ls = text.split(b'\n')
    i = max(k for k, l in enumerate(ls) if l == b'# case')
    keys, secs, cur = {}, {}, None
    for l in ls[i + 1:-1]:
        c = b'' if l == b'#' else l[2:]
        if c.startswith(b'--- '):
            cur = c[4:].decode(); secs[cur] = []
        elif cur is not None:
            secs[cur].append(c)
        else:
            k, _, v = c.decode('latin-1').partition(': ')
            keys[k] = v.encode('latin-1')
    out = {}
    for s, body in secs.items():
        data = b'\n'.join(body) + (b'\n' if body else b'')
        if s == 'stdout' and 'noeol' in keys and data:
            data = data[:-1]
        out[s] = data
    return keys, out


def main():
    args = sys.argv[1:]
    check = '--check' in args
    args = [a for a in args if a != '--check']
    d, names = args[0], args[1:]
    for n in names:
        src = read(os.path.join(d, n + '.rux'))
        if b'\n# case\n' in b'\n' + src:
            raise SystemExit('%s: already a case' % n)
        blk, hand, used = block(d, n)
        sep = b'' if src.endswith(b'\n') or not src else b'\n'
        text = src + sep + b'\n' + blk
        keys, secs = extract(text)
        # the round trip: every file the block stands for comes back with the same bytes
        get = lambda e: read(os.path.join(d, '%s.%s' % (n, e)))
        for e in used:
            if e in ('rux',):
                continue
            if e in SECNAME and e != 'err':
                if e == 'rul' and hand:
                    continue
                assert secs[SECNAME[e]] == get(e), (n, e)
            elif e == 'err':
                assert secs['stderr'] == get('err'), (n, e)
            elif e == 'verr':
                assert secs['stderr'] == get('verr'), (n, e)
            elif e == 'code':
                assert keys['exit'] == get('code').rstrip(b'\n'), (n, e)
            elif e == 'rl' and not hand:
                assert keys['rl-sha256'] == hashlib.sha256(get('rl')).hexdigest().encode(), (n, e)
            elif e == 'hand':
                assert hand[1] == (get('hand') or get('rul')), (n, e)
            elif e in ('args', 'gold', 'conv'):
                assert keys[e] == get(e).rstrip(b'\n'), (n, e)
            elif e == 'link':
                assert keys['link'] + b'\n' + keys['link-output'] + b'\n' == get('link'), (n, e)
            elif e == 'runargs':
                assert keys['run-dir'] + b'\n' + keys['run-args'] + b'\n' == get('runargs'), (n, e)
        if check:
            continue
        with open(os.path.join(d, n + '.rux'), 'wb') as f:
            f.write(text)
        if hand:
            with open(os.path.join(d, hand[0]), 'wb') as f:
                f.write(hand[1])
        for e in set(used):
            p = os.path.join(d, '%s.%s' % (n, e))
            if os.path.exists(p):
                os.remove(p)
    print('converted %d' % len(names) if not check else 'checked %d' % len(names))


main()
