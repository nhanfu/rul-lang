#!/usr/bin/env python3
"""rux/tools/prof.py: `rul prof` (N3 step A3). Runs a program under `perf record` and groups the samples per
node of the .rl image and per line of the .rux source, through the node map of `x64 --map` (N3 step A2).

Usage: prof.py [--top N] [--keep] FILE [-- ARGS...]
  FILE   a .rux program (lowered by rux) or a .rul program; ARGS go to the program, its stdin and stdout are
         the terminal's
  --top  rows of each table (default 15); --keep: keep the build and the samples in /tmp (their path is printed)

The program is built as `rul build` builds it, except that x64 runs with --map: the optimizing generator is then
off, because its instructions do not belong to one node each (x6/nmap.rux). The profile is that of the node by
node generator, so its times are not those of the default executable. The tables say so.

Mapping: a sample's address is in the map's node range (or in a named runtime range); the node's index is the
line of `asm --lines` (one line per node, the .rul line of the node); the .rul line belongs to the last
`# NAME:LINE` comment before it, which rux writes before each statement (LINE is the .rux line). A .rul
program has no such comments: its table then shows .rul lines.

Pure Python 3 standard library; needs perf (Linux), and the built tools in rux/build.
Exit 0 with the tables; 1 when the program cannot be built or profiled (the reason is printed).
"""
import bisect
import os
import re
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
R = os.path.dirname(os.path.dirname(HERE))
BUILD = os.path.join(R, 'rux', 'build')
TOOLS = {'rux': os.path.join(BUILD, 'rux'), 'asm': os.path.join(BUILD, 'asm'),
         'vfy': os.path.join(BUILD, 'vfy'), 'x64': os.path.join(BUILD, 'x64')}
COMMENT = re.compile(r'^# .*:(\d+)\s*$')
# sampled addresses from here on are the kernel's (x86-64 canonical high half)
KERNEL_LOW = 0xffff800000000000


def fail(msg):
    sys.stderr.write('rul prof: %s\n' % msg)
    sys.exit(1)


def run(cmd, stdin_path=None, stdout_path=None, what=''):
    """run cmd with stdin from a file and stdout to a file; a failure stops with the tool's first stderr line"""
    with open(stdin_path, 'rb') if stdin_path else open(os.devnull, 'rb') as fi:
        with open(stdout_path, 'wb') if stdout_path else open(os.devnull, 'wb') as fo:
            p = subprocess.run(cmd, stdin=fi, stdout=fo, stderr=subprocess.PIPE)
    if p.returncode != 0:
        first = (p.stderr.decode('utf-8', 'replace').strip().split('\n') or [''])[0]
        fail('%s failed (exit %d): %s' % (what, p.returncode, first))
    return p


def build(src, tmp):
    """the .rul text, the executable, its node map and the `asm --lines` listing of the program"""
    name = os.path.basename(src)
    rul = os.path.join(tmp, 'prog.rul')
    if src.endswith('.rux'):
        run([TOOLS['rux'], name], stdin_path=src, stdout_path=rul, what='rux')
    else:
        shutil.copyfile(src, rul)
    rl, vrl = os.path.join(tmp, 'prog.rl'), os.path.join(tmp, 'prog.vrl')
    run([TOOLS['asm']], stdin_path=rul, stdout_path=rl, what='asm')
    run([TOOLS['vfy']], stdin_path=rl, stdout_path=vrl, what='vfy')
    exe, mp = os.path.join(tmp, 'prog'), os.path.join(tmp, 'prog.map')
    p = subprocess.run([TOOLS['x64'], '--map=' + mp], stdin=open(vrl, 'rb'), stdout=open(exe, 'wb'),
                       stderr=subprocess.PIPE)
    if p.returncode != 0 or p.stderr:
        fail('x64 --map failed (exit %d): %s' % (p.returncode, p.stderr.decode('utf-8', 'replace').strip()))
    os.chmod(exe, 0o755)
    lines = os.path.join(tmp, 'prog.lines')
    run([TOOLS['asm'], '--lines'], stdin_path=rul, stdout_path=lines, what='asm --lines')
    return rul, exe, mp, lines


def read_map(path):
    """the ranges of the map as sorted starts, their ends and labels; labels are ('node', index) or ('region', name)"""
    starts, ends, labels = [], [], []
    with open(path) as f:
        head = f.readline().strip()
        if head != 'nodemap 1':
            fail('not a node map: %s' % path)
        f.readline()  # text start and end: the ranges below tile them
        for line in f:
            parts = line.split()
            if not parts:
                continue
            kind, idn, a, b = parts[0], parts[1], int(parts[2], 16), int(parts[3], 16)
            starts.append(a)
            ends.append(b)
            labels.append(('node', int(idn)) if kind == 'node' else ('region', kind))
    return starts, ends, labels


def rux_lines(rul_path):
    """for each .rul line (1-based, index n), the .rux line of its statement, or 0 when there is no comment before it"""
    out = [0]
    cur = 0
    with open(rul_path) as f:
        for line in f:
            m = COMMENT.match(line.rstrip('\n'))
            if m:
                cur = int(m.group(1))
            out.append(cur)
    return out


def main(argv):
    top, keep, args, prog = 15, False, [], None
    i = 0
    while i < len(argv):
        a = argv[i]
        if a == '--':
            args = argv[i + 1:]
            break
        if a == '--top' and i + 1 < len(argv):
            top = int(argv[i + 1])
            i += 2
            continue
        if a == '--keep':
            keep = True
        elif prog is None:
            prog = a
        else:
            fail('unexpected argument %s (the program arguments go after --)' % a)
        i += 1
    if prog is None:
        fail('usage: rul prof [--top N] [--keep] FILE [-- ARGS...]')
    if not os.path.isfile(prog):
        fail('no such file: %s' % prog)
    if not shutil.which('perf'):
        fail('perf is not installed; valgrind --tool=callgrind is not used by this tool (not implemented)')
    tmp = tempfile.mkdtemp(prefix='rulprof-')
    try:
        rul, exe, mp, lines_path = build(os.path.abspath(prog), tmp)
        data = os.path.join(tmp, 'perf.data')
        p = subprocess.run(['perf', 'record', '-q', '-e', 'cpu-clock', '-F', '2000', '-o', data, '--', exe] + args,
                           stderr=subprocess.PIPE)
        if p.returncode != 0 or not os.path.exists(data):
            msg = p.stderr.decode('utf-8', 'replace').strip().split('\n')
            fail('perf record failed (exit %d): %s; valgrind is not used by this tool' % (p.returncode, msg[-1] if msg else ''))
        q = subprocess.run(['perf', 'script', '-i', data, '-F', 'ip'], stdout=subprocess.PIPE,
                           stderr=subprocess.PIPE)
        if q.returncode != 0:
            fail('perf script failed: %s' % q.stderr.decode('utf-8', 'replace').strip())
        s = q.stdout.decode()
        ips = [int(t, 16) for t in (x.strip() for x in s.split('\n')) if t]
        starts, ends, labels = read_map(mp)
        node_line = [int(x) for x in open(lines_path).read().split()]
        rl = rux_lines(rul)
        rul_text = open(rul).read().split('\n')
        src_text = open(prog).read().split('\n') if prog.endswith('.rux') else rul_text
        # by_line: per .rux line (or per .rul line when the program has no .rux comments); the .rul line of a node is
        # node_line[node]; by_region: samples in a named runtime range; kernel and unmapped addresses are counted apart
        by_line, by_node, by_region = {}, {}, {}
        unknown = kernel = 0
        for ip in ips:
            k = bisect.bisect_right(starts, ip) - 1
            if ip >= KERNEL_LOW:
                kernel += 1
                continue
            if k < 0 or ip >= ends[k]:
                unknown += 1
                continue
            kind, v = labels[k]
            if kind == 'node':
                by_node[v] = by_node.get(v, 0) + 1
                rul_ln = node_line[v]
                rux_ln = rl[rul_ln] if rul_ln < len(rl) else 0
                key = (rux_ln, 0) if rux_ln else (0, rul_ln)
                by_line[key] = by_line.get(key, 0) + 1
            else:
                by_region[v] = by_region.get(v, 0) + 1
        total = len(ips)
        print('rul prof: %s, %d samples (perf cpu-clock, 2000 Hz); profile of the node by node generator (--map)'
              % (os.path.basename(prog), total))
        print('samples      %  line  source')
        rows = sorted(by_line.items(), key=lambda kv: -kv[1])[:top]
        for (rux_ln, rul_ln), n in rows:
            if rux_ln:
                text = src_text[rux_ln - 1].strip() if rux_ln <= len(src_text) else ''
                where = '%5d' % rux_ln
            else:
                text = rul_text[rul_ln - 1].strip() if rul_ln <= len(rul_text) else ''
                where = ' .rul %d' % rul_ln
            print('%7d %6.1f%%  %s  %s' % (n, 100.0 * n / max(total, 1), where, text[:70]))
        for name, n in sorted(by_region.items(), key=lambda kv: -kv[1]):
            print('%7d %6.1f%%  %5s  named region: %s' % (n, 100.0 * n / max(total, 1), '-', name))
        if kernel:
            print('%7d %6.1f%%  %5s  kernel (system calls, page faults)' % (kernel, 100.0 * kernel / max(total, 1), '-'))
        if unknown:
            print('%7d %6.1f%%  %5s  outside the map' % (unknown, 100.0 * unknown / max(total, 1), '-'))
        print('\nnodes (top %d): samples  node  .rul line' % top)
        for v, n in sorted(by_node.items(), key=lambda kv: -kv[1])[:top]:
            print('%16d  %4d  %d' % (n, v, node_line[v]))
        if keep:
            print('kept: %s' % tmp)
    finally:
        if not keep:
            shutil.rmtree(tmp, ignore_errors=True)
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
