#!/usr/bin/env python3
# (Capture wrapper used when the Rust tests were captured: the test binaries rul, rul-mcp and rul-bench
# were replaced by `exec python3 capwrap.py <real binary> "$@"`, which logs each CLI run under
# RUL_CAPTURE_DIR/cli__<test binary>/.)
# capture wrapper: runs <real> with the same argv, streaming stdin/stdout/stderr, and logs the run
import os, sys, subprocess, threading, time, json, hashlib
real = sys.argv[1]; args = sys.argv[2:]
cap = os.environ.get('RUL_CAPTURE_DIR')
def snap(d, limit=4 << 20):
    out = {}
    total = 0
    for root, dirs, files in os.walk(d):
        dirs[:] = [x for x in dirs if x not in ('.git', 'target')]
        for f in files:
            p = os.path.join(root, f)
            try:
                st = os.stat(p)
                if st.st_size > (1 << 20) or total > limit: out[os.path.relpath(p, d)] = None; continue
                b = open(p, 'rb').read(); total += len(b)
                out[os.path.relpath(p, d)] = b.hex()
            except Exception:
                pass
        if len(out) > 400: break
    return out
rec = {'exe': os.path.basename(real), 'args': args, 'cwd': os.getcwd()}
if cap:
    try:
        pp = open('/proc/%d/cmdline' % os.getppid(), 'rb').read().split(b'\0')[0].decode(errors='replace')
    except Exception:
        pp = '?'
    rec['parent'] = os.path.basename(pp)
    cwd = os.getcwd()
    rec['files'] = snap(cwd) if cwd not in ('/', os.path.expanduser('~')) and not cwd.startswith('/home/claude/cap') else {}
    rec['env'] = {k: v for k, v in os.environ.items() if k.startswith('RUL') or k in ('PATH',)}
p = subprocess.Popen([real] + args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
inb, outb, errb = [], [], []
def pump(src, dst, log, close_dst=False):
    while True:
        try:
            b = os.read(src.fileno(), 65536)
        except Exception:
            b = b''
        if not b: break
        log.append(b)
        try:
            dst.write(b); dst.flush()
        except Exception:
            pass
    if close_dst:
        try: dst.close()
        except Exception: pass
ti = threading.Thread(target=pump, args=(sys.stdin.buffer, p.stdin, inb, True), daemon=True)
to = threading.Thread(target=pump, args=(p.stdout, sys.stdout.buffer, outb))
te = threading.Thread(target=pump, args=(p.stderr, sys.stderr.buffer, errb))
ti.start(); to.start(); te.start()
code = p.wait(); to.join(); te.join()
if cap:
    rec['stdin'] = b''.join(inb).hex(); rec['stdout'] = b''.join(outb).hex(); rec['stderr'] = b''.join(errb).hex(); rec['code'] = code
    d = os.path.join(cap, 'cli__' + rec.get('parent', '?'))
    os.makedirs(d, exist_ok=True)
    n = '%d_%d_%s' % (time.time_ns(), os.getpid(), hashlib.sha1(repr(args).encode()).hexdigest()[:8])
    with open(os.path.join(d, n + '.json'), 'w') as f: json.dump(rec, f)
sys.exit(code if code >= 0 else 128 - code)
