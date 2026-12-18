#!/usr/bin/env python3
# selfhost/golden/cap/cap.py: the Rust test suite (src/*_tests.rs, tests/*.rs) as goldens for the Rul
# toolchain. The Rust tests were run once with a capture hook (RUL_CAPTURE_DIR, see TESTS.md): every
# .rul source the assembler saw, every image the verifier saw (.rl; .lib.rl in module or shared-library
# mode) and every run of a compiled executable (its arguments, stdin, data file, working-directory
# files) was written under the name of the test that made it. `import` packs that capture here,
# `regen` records what the Rust oracle (target/release/rul) does with it, `check` runs the Rul
# toolchain (selfhost/build) on the same inputs and compares.
#
#   progs/<group>.pack.xz  the programs of one test file (name = <fnv64 of the bytes>.<rul|rl|lib.rl>)
#   runs/<group>.pack.xz   its executable runs (name = run<k>, a record: see rec_*)
#   exp/<group>.pack.xz    the oracle results: for a program, `rul check --json [--module] <p>`; for a
#                          run, `rul build` of its program, then the executable on the recorded inputs
#                          (exit code, stdout, stderr; times and paths normalized by norm())
#   red.txt                known divergences, `<group>/<name><TAB>reason`: reported, not counted
#
# Usage: cap.py import <capture dir> | cap.py regen [group...] | cap.py check [-j N] [-v] [group...]
# check prints `cap: N same, M different, K unsupported, R red, D not compared` and exits 1 when M > 0;
# a run whose oracle output differs between two runs is recorded as `nondet` and not compared. A run whose
# program the Rul backend does not compile (`unsupported` from rulc or x64) counts as unsupported.
import os, sys, io, lzma, re, json, shutil, subprocess, tempfile, hashlib, multiprocessing
D = os.path.dirname(os.path.abspath(__file__))
R = os.path.abspath(os.path.join(D, '..', '..', '..'))
ORACLE = os.environ.get('RUL_ORACLE', os.path.join(R, 'target', 'release', 'rul'))
RUL = os.environ.get('RUL_SELF', os.path.join(R, 'selfhost', 'build', 'rul'))
ENV = {'PATH': '/usr/bin:/bin', 'HOME': '/nonexistent', 'LC_ALL': 'C'}
MAXRUN = 1 << 20

def pack(entries):
    b = io.BytesIO()
    for name, data in entries:
        b.write(name.encode() + b'\n' + str(len(data)).encode() + b'\n' + data + b'\n')
    return lzma.compress(b.getvalue(), preset=9 | lzma.PRESET_EXTREME)

def unpack(path):
    raw = lzma.decompress(open(path, 'rb').read())
    out, i = [], 0
    while i < len(raw):
        j = raw.index(b'\n', i); name = raw[i:j].decode()
        k = raw.index(b'\n', j + 1); n = int(raw[j + 1:k])
        out.append((name, raw[k + 1:k + 1 + n])); i = k + 2 + n
    return out

def group_of(label, tests_dir):
    if label.startswith('cli__'):
        return label[5:].rsplit('-', 1)[0]
    if label == 'proc__python3':
        return 'cli_children'
    if label.startswith('proc__'):
        return 'rul_bench_unit'
    if '__' in label:
        g = label.split('__')[0]
        return 'lib_unit' if g == 'tests' else g
    for f in sorted(os.listdir(tests_dir)):
        if f.endswith('.rs') and re.search(r'\bfn ' + re.escape(label) + r'\b', open(os.path.join(tests_dir, f), encoding='utf-8', errors='replace').read()):
            return f[:-3]
    return 'other'

def hx(s):
    return bytes.fromhex(s) if s and s != '-' else b''

def do_import(cap):
    progs, runs = {}, {}
    for label in sorted(os.listdir(cap)):
        g = group_of(label, os.path.join(R, 'tests'))
        d = os.path.join(cap, label)
        for f in sorted(os.listdir(d)):
            p = os.path.join(d, f)
            if f.endswith('.meta') or f.endswith('.json'):
                continue
            if f.startswith('run'):
                rec = dict(l.split(' ', 1) for l in open(p).read().splitlines() if ' ' in l)
                ph, tgt = rec.get('prog', '? ?').split(' ')
                if ph == '?' or tgt != 'X86_64Linux':
                    continue
                if len(rec.get('data', '')) // 2 > MAXRUN or len(rec.get('stdin', '')) // 2 > MAXRUN or len(rec.get('cwdfiles', '')) // 2 > MAXRUN:
                    continue
                runs.setdefault(g, {})[(ph, rec['kind'], rec.get('args', ''), rec.get('stdin', ''), rec.get('data', '-'), rec.get('cwdfiles', '-'))] = 1
                continue
            progs.setdefault(g, {})[f] = open(p, 'rb').read()
    for sub in ('progs', 'runs'):
        shutil.rmtree(os.path.join(D, sub), ignore_errors=True); os.makedirs(os.path.join(D, sub))
    allp = {}
    for g, m in progs.items():
        for k, v in m.items():
            allp[k.split('.')[0]] = v
    np = nr = 0
    for g in sorted(progs):
        ents = sorted(progs[g].items()); np += len(ents)
        open(os.path.join(D, 'progs', g + '.pack.xz'), 'wb').write(pack([(k, v) for k, v in ents]))
    for g in sorted(runs):
        ents = []
        for i, key in enumerate(sorted(runs[g])):
            ph, kind, args, stdin, data, cwdf = key
            if ph not in allp:
                continue
            body = json.dumps({'prog': ph, 'kind': kind, 'args': args, 'stdin': stdin, 'data': data, 'cwdfiles': cwdf}).encode()
            ents.append(('run%05d' % i, body))
        nr += len(ents)
        # the run's program goes in this group's progs pack if another group holds it
        pp = os.path.join(D, 'progs', g + '.pack.xz')
        have = dict(unpack(pp)) if os.path.exists(pp) else {}
        names = {k.split('.')[0] for k in have}
        add = False
        for _, body in ents:
            h = json.loads(body)['prog']
            if h not in names:
                have[h + '.rl'] = allp[h]; names.add(h); add = True
        if add:
            open(pp, 'wb').write(pack(sorted(have.items())))
        open(os.path.join(D, 'runs', g + '.pack.xz'), 'wb').write(pack(ents))
    print('imported %d programs and %d runs in %d groups' % (np, nr, len(set(progs) | set(runs))))

def norm(b):
    b = re.sub(rb'"verify_ns":[0-9]+', b'"verify_ns":N', b)
    b = re.sub(rb'/tmp/capw[^/"\s]*/', b'W/', b)
    return b

def run(cmd, cwd, stdin=b'', timeout=60):
    try:
        p = subprocess.run(cmd, cwd=cwd, input=stdin, capture_output=True, timeout=timeout, env=ENV)
        return p.returncode, p.stdout, p.stderr
    except subprocess.TimeoutExpired:
        return 'timeout', b'', b''

def ser(code, out, err):
    return str(code).encode() + b'\0' + norm(out) + b'\0' + norm(err)

def work_prog(tool, name, data, w):
    ext = '.rul' if name.endswith('.rul') else '.rl'
    f = 'p' + ext
    open(os.path.join(w, f), 'wb').write(data)
    flags = ['--module'] if name.endswith('.lib.rl') else []
    return ser(*run([tool, 'check', '--json'] + flags + [f], w))

def work_run(tool, rec, progs, w):
    data = progs.get(rec['prog'] + '.rl') or progs.get(rec['prog'] + '.lib.rl')
    if data is None:
        return b'noprog'
    for x in os.listdir(w):
        p = os.path.join(w, x)
        shutil.rmtree(p) if os.path.isdir(p) else os.remove(p)
    open(os.path.join(w, 'p.rl'), 'wb').write(data)
    c, o, e = run([tool, 'build', 'p.rl'], w, timeout=120)
    exe = os.path.join(w, 'build', 'p')
    if c != 0 or not os.path.exists(exe):
        return b'build\0' + ser(c, o, e)
    os.rename(exe, os.path.join(w, 'exe')); shutil.rmtree(os.path.join(w, 'build'), ignore_errors=True); os.remove(os.path.join(w, 'p.rl'))
    args = [hx(a) for a in rec['args'].split(',') if a] if rec['args'] else []
    if rec['kind'] == 'data':
        open(os.path.join(w, 'arena.bin'), 'wb').write(hx(rec['data']))
        args = [b'arena.bin']
    cwd = w
    if rec['cwdfiles'] not in ('-', ''):
        cwd = os.path.join(w, 'cwd'); os.makedirs(cwd)
        for ent in rec['cwdfiles'].split(';'):
            if '=' in ent:
                n, v = ent.split('=', 1)
                open(os.path.join(cwd, hx(n).decode(errors='replace').replace('/', '_')), 'wb').write(hx(v))
    return ser(*run([os.path.join(w, 'exe')] + args, cwd, hx(rec['stdin']), timeout=60))

def job(a):
    tool, g, kind, name, payload, progs = a
    w = tempfile.mkdtemp(prefix='capw')
    try:
        if kind == 'p':
            return (g, name, work_prog(tool, name, payload, w))
        r = work_run(tool, json.loads(payload), progs, w)
        # regen: a run whose output differs between two runs (addresses, clocks) is not compared
        if tool == ORACLE and r != work_run(tool, json.loads(payload), progs, w):
            return (g, name, b'nondet')
        return (g, name, r)
    finally:
        shutil.rmtree(w, ignore_errors=True)

def jobs(tool, groups):
    out = []
    for g in groups:
        progs = dict(unpack(os.path.join(D, 'progs', g + '.pack.xz'))) if os.path.exists(os.path.join(D, 'progs', g + '.pack.xz')) else {}
        for n, b in progs.items():
            out.append((tool, g, 'p', n, b, None))
        rp = os.path.join(D, 'runs', g + '.pack.xz')
        if os.path.exists(rp):
            rprogs = {}
            for n, b in unpack(rp):
                h = json.loads(b)['prog']
                rprogs = {k: v for k, v in progs.items() if k.split('.')[0] == h}
                out.append((tool, g, 'r', n, b, rprogs))
    return out

def groups(args):
    allg = sorted({f.split('.')[0] for sub in ('progs', 'runs') for f in os.listdir(os.path.join(D, sub))})
    return args or allg

def do_regen(args, nj):
    gs = groups(args)
    res = {}
    with multiprocessing.Pool(nj) as pool:
        for g, n, r in pool.imap_unordered(job, jobs(ORACLE, gs), chunksize=8):
            res.setdefault(g, []).append((n, r))
    os.makedirs(os.path.join(D, 'exp'), exist_ok=True)
    for g in gs:
        open(os.path.join(D, 'exp', g + '.pack.xz'), 'wb').write(pack(sorted(res.get(g, []))))
    print('recorded %d results' % sum(len(v) for v in res.values()))

def unsupported(r):
    return b'rul-selfhost:' in r or b'ERR unsupported' in r

def do_check(args, nj, verbose):
    gs = groups(args)
    red = {}
    rp = os.path.join(D, 'red.txt')
    if os.path.exists(rp):
        for l in open(rp, encoding='utf-8'):
            if l.strip() and not l.startswith('#'):
                k, _, why = l.rstrip('\n').partition('\t'); red[k] = why
    exp = {}
    for g in gs:
        for n, r in unpack(os.path.join(D, 'exp', g + '.pack.xz')):
            exp[(g, n)] = r
    same = diff = uns = nred = nnd = 0
    per = {}
    with multiprocessing.Pool(nj) as pool:
        for g, n, r in pool.imap_unordered(job, jobs(RUL, gs), chunksize=8):
            e = exp.get((g, n))
            st = per.setdefault(g, [0, 0, 0, 0])
            if e == b'nondet':
                nnd += 1
                continue
            if r == e:
                same += 1; st[0] += 1
            elif unsupported(r):
                uns += 1; st[2] += 1
            elif g + '/' + n in red:
                nred += 1; st[3] += 1
            else:
                diff += 1; st[1] += 1
                if verbose:
                    print('DIFF %s/%s' % (g, n)); print('  want: %r' % (e or b'')[:300]); print('  got:  %r' % r[:300])
    for g in sorted(per):
        print('  %-45s %d same, %d different, %d unsupported, %d red' % ((g,) + tuple(per[g])))
    print('cap: %d same, %d different, %d unsupported, %d red, %d not compared (non-deterministic)' % (same, diff, uns, nred, nnd))
    return diff == 0

if __name__ == '__main__':
    a = sys.argv[1:]
    nj = 4; v = False
    if '-j' in a:
        i = a.index('-j'); nj = int(a[i + 1]); del a[i:i + 2]
    if '-v' in a:
        a.remove('-v'); v = True
    if not a:
        sys.exit(__doc__ or 'usage: cap.py import|regen|check')
    if a[0] == 'import':
        do_import(a[1])
    elif a[0] == 'regen':
        do_regen(a[1:], nj)
    elif a[0] == 'check':
        sys.exit(0 if do_check(a[1:], nj, v) else 1)
