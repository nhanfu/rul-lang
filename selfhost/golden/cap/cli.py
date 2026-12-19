#!/usr/bin/env python3
# selfhost/golden/cap/cli.py: the command-line runs of the Rust test suite (tests/cli_*.rs,
# tests/desktop_host_v12.rs, tests/mcp_stdio_v10.rs) as goldens for the Rul tools. The tests were run
# once with `rul`, `rul-mcp` and `rul-bench` replaced by a logging wrapper (capwrap.py): each run's
# arguments, working directory files, the files its arguments name (before and after the run), stdin,
# environment (RUL_* only), stdout, stderr and exit code. `import` packs them here, `regen` replays each
# run with the Rust oracle (RUL_ORACLE, its directory also holds rul-mcp and rul-bench) and records the
# result, `check` replays them with the Rul tools (selfhost/build: rul, mcp, rul-bench) and compares.
#
# A replay gets a fresh directory T: an absolute path P of the capture becomes T + P, except a path in
# the repository checkout (/home/claude/cap at capture time), which becomes the same path in this
# repository. The result is the exit code, stdout, stderr and the files the run wrote or changed among
# the paths its arguments name, with T and the repository path replaced by placeholders and times
# normalized (norm). A run whose oracle result differs between two replays is recorded as nondet.
#
#   cli/runs.pack.xz  the runs (name = <test binary>/<k>, a JSON record)
#   cli/exp.pack.xz   the oracle results
#
# Usage: cli.py import <capture dir> | cli.py regen | cli.py check [-j N] [-v] [name prefix...]
import os, sys, re, json, shutil, subprocess, tempfile, multiprocessing, hashlib
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from cap import pack, unpack, D, R
C = os.path.join(D, 'cli')
CAPROOT = '/home/claude/cap'
ORACLE = os.environ.get('RUL_ORACLE', os.path.join(R, 'target', 'release', 'rul'))
SELF = os.path.join(R, 'selfhost', 'build')

def tools(oracle):
    if oracle:
        d = os.path.dirname(os.path.abspath(ORACLE))
        return {'rul': ORACLE, 'rul-mcp': os.path.join(d, 'rul-mcp'), 'rul-bench': os.path.join(d, 'rul-bench')}
    return {'rul': os.path.join(SELF, 'rul'), 'rul-mcp': os.path.join(SELF, 'mcp'), 'rul-bench': os.path.join(SELF, 'rul-bench')}

def do_import(capdir):
    ents = []
    for label in sorted(os.listdir(capdir)):
        if not label.startswith('cli__'):
            continue
        d = os.path.join(capdir, label)
        recs = []
        for f in sorted(os.listdir(d)):
            if f.endswith('.json'):
                r = json.load(open(os.path.join(d, f)))
                recs.append(r)
        for k, r in enumerate(recs):
            keep = {x: r.get(x) for x in ('exe', 'args', 'cwd', 'files', 'argfiles', 'outfiles', 'stdin')}
            keep['env'] = {a: b for a, b in (r.get('env') or {}).items() if a.startswith('RUL') and a != 'RUL_CAPTURE_DIR'}
            ents.append(('%s/%03d' % (label[5:].rsplit('-', 1)[0], k), json.dumps(keep, sort_keys=True).encode()))
    os.makedirs(C, exist_ok=True)
    open(os.path.join(C, 'runs.pack.xz'), 'wb').write(pack(ents))
    print('imported %d runs' % len(ents))

def mp(p, t):
    if p == CAPROOT or p.startswith(CAPROOT + '/'):
        return R + p[len(CAPROOT):]
    if p.startswith('/'):
        return t + p
    return p

def marg(a, t):
    if a.startswith('/'):
        return mp(a, t)
    if '=' in a and a.split('=', 1)[1].startswith('/'):
        k, v = a.split('=', 1)
        return k + '=' + mp(v, t)
    return a

def norm(b, t):
    b = b.replace(t.encode(), b'<T>').replace(R.encode(), b'<R>')
    b = re.sub(rb'"verify_ns":[0-9]+', b'"verify_ns":N', b)
    b = re.sub(rb'((?:Time|Verify|Codegen|Total|verify|codegen|total)[=:] ?)[0-9.]+ ?(ns|us|ms|s)\b', rb'\1N \2', b)
    b = re.sub(rb'"(elapsed|time|duration)_(ns|us|ms)":[0-9.]+', rb'"\1_\2":N', b)
    # The Rul back ends lay out native code their own way (selfhost/x64.rul links the runtime blob
    # selfhost/rt), so a built executable or library has another size and other bytes than the Rust
    # oracle's. Its behaviour is what must match, and the captured tests run what they build.
    b = re.sub(rb'\([0-9]+ B (ELF64|Mach-O|PE32)', rb'(N B \1', b)
    return b

def native_kind(b):
    # what a native file is, without its bytes: ELF e_type and e_machine, Mach-O filetype and cputype,
    # PE machine and characteristics (0x2000 = DLL); None for anything else
    import struct
    if b[:4] == b'\x7fELF' and len(b) >= 20:
        return b'elf:%d:%d' % struct.unpack_from('<HH', b, 16)
    if b[:4] == b'\xcf\xfa\xed\xfe' and len(b) >= 16:
        cpu, _, ft = struct.unpack_from('<III', b, 4)
        return b'macho:%d:%d' % (ft, cpu)
    if b[:2] == b'MZ' and len(b) >= 64:
        pe = struct.unpack_from('<I', b, 60)[0]
        if b[pe:pe + 4] == b'PE\0\0' and len(b) >= pe + 24:
            mach, = struct.unpack_from('<H', b, pe + 4)
            ch, = struct.unpack_from('<H', b, pe + 22)
            return b'pe:%d:%d' % (mach, ch & 0x2000)
    return None

def write(p, data):
    os.makedirs(os.path.dirname(p), exist_ok=True)
    open(p, 'wb').write(data)

def replay(rec, oracle):
    t = tempfile.mkdtemp(prefix='capc')
    try:
        cwd = rec['cwd']
        wd = os.path.join(t, 'capcwd') if cwd == CAPROOT else mp(cwd, t)
        os.makedirs(wd, exist_ok=True)
        for n, v in (rec.get('files') or {}).items():
            if v is not None:
                write(os.path.join(wd, n), bytes.fromhex(v))
        argfiles = rec.get('argfiles') or {}
        for p, v in argfiles.items():
            q = mp(p, t)
            if q.startswith(R + '/') or q == R:
                continue
            if not os.path.exists(q):
                write(q, bytes.fromhex(v))
        stub = os.path.join(t, 'bin')
        os.makedirs(stub, exist_ok=True)
        write(os.path.join(stub, 'gh'), b'#!/bin/sh\necho "gh stub: refused" >&2\nexit 1\n')
        os.chmod(os.path.join(stub, 'gh'), 0o755)
        env = {'PATH': stub + ':/usr/bin:/bin', 'HOME': '/nonexistent', 'LC_ALL': 'C'}
        env.update(rec.get('env') or {})
        exe = tools(oracle)[rec['exe'].replace('.real', '')]
        args = [marg(a, t) for a in rec['args']]
        try:
            p = subprocess.run([exe] + args, cwd=wd, input=bytes.fromhex(rec.get('stdin') or ''),
                               capture_output=True, timeout=120, env=env)
            code, out, err = p.returncode, p.stdout, p.stderr
        except subprocess.TimeoutExpired:
            code, out, err = 'timeout', b'', b''
        res = [str(code).encode(), norm(out, t), norm(err, t)]
        for p in sorted(rec.get('outfiles') or {}):
            if argfiles.get(p) == (rec['outfiles'] or {}).get(p):
                continue
            q = mp(p, t)
            if os.path.isfile(q):
                data = open(q, 'rb').read()
                nk = native_kind(data)
                if nk is not None:
                    res.append(p.encode() + b'=native:' + nk)
                else:
                    res.append(p.encode() + b'=' + hashlib.sha1(norm(data, t)).hexdigest().encode())
            else:
                res.append(p.encode() + b'=missing')
        return b'\0'.join(res)
    finally:
        shutil.rmtree(t, ignore_errors=True)

def job(a):
    name, body, oracle = a
    rec = json.loads(body)
    r = replay(rec, oracle)
    if oracle and r != replay(rec, oracle):
        return name, b'nondet'
    return name, r

def unsupported(r):
    return b'rul-selfhost:' in r or b'ERR unsupported' in r

def main():
    a = sys.argv[1:]
    nj = 4; verbose = False
    if '-j' in a:
        i = a.index('-j'); nj = int(a[i + 1]); del a[i:i + 2]
    if '-v' in a:
        a.remove('-v'); verbose = True
    if not a:
        sys.exit('usage: cli.py import <capture dir> | regen | check [-j N] [-v] [name prefix...]')
    if a[0] == 'import':
        return do_import(a[1])
    runs = unpack(os.path.join(C, 'runs.pack.xz'))
    only = a[1:]
    if only and a[0] == 'check':
        runs = [(n, b) for n, b in runs if any(n.startswith(o) for o in only)]
    oracle = a[0] == 'regen'
    with multiprocessing.Pool(nj) as pool:
        res = dict(pool.imap_unordered(job, [(n, b, oracle) for n, b in runs], chunksize=2))
    if oracle:
        open(os.path.join(C, 'exp.pack.xz'), 'wb').write(pack(sorted(res.items())))
        print('recorded %d results (%d nondet)' % (len(res), sum(1 for v in res.values() if v == b'nondet')))
        return
    exp = dict(unpack(os.path.join(C, 'exp.pack.xz')))
    red = {}
    rp = os.path.join(C, 'red.txt')
    if os.path.exists(rp):
        for l in open(rp, encoding='utf-8'):
            if l.strip() and not l.startswith('#'):
                k, _, why = l.rstrip('\n').partition('\t'); red[k] = why
    same = diff = uns = nred = nnd = 0
    for n in sorted(res):
        if n not in exp:
            continue
        e, r = exp.get(n), res[n]
        if e == b'nondet':
            nnd += 1
        elif r == e:
            same += 1
        elif n in red:
            nred += 1
        elif unsupported(r):
            uns += 1
            if verbose:
                print('UNSUPPORTED %s: %r' % (n, r[:300]))
        else:
            diff += 1
            if verbose:
                print('DIFF %s' % n)
                for x, y in zip((e or b'').split(b'\0'), r.split(b'\0')):
                    if x != y:
                        print('  want: %r' % x[:400]); print('  got:  %r' % y[:400])
    print('cli: %d same, %d different, %d unsupported, %d red, %d not compared (non-deterministic)' % (same, diff, uns, nred, nnd))
    sys.exit(1 if diff else 0)

if __name__ == '__main__':
    main()
