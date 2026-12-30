#!/usr/bin/env python3
"""rux/check_nodemap.py: checks the node map of `x64 --map=PATH` (N3 step A2) against its executable.

Usage: check_nodemap.py EXE MAP LINES
  EXE    the ELF executable; MAP the map file; LINES the output of `asm --lines` of the same .rul
         (one line per node: its .rul line, so the count must equal the number of nodes)
Checks: the text (from the ELF entry point to the end the map gives) is covered by the ranges
exactly once, in order, with no gap or overlap; node indices are 0..N-1; the node code decodes into
whole instructions (objdump) and are listed when they do not: a node may embed data of its own (a jump table,
a call table), and a named region holds data (the runtime's messages). Those bytes still belong to their range,
which is what the coverage check requires. Pure Python 3 standard library, plus objdump for the decoding.
Exit 0 when the map is right, 1 with the errors otherwise.
"""
import struct, subprocess, sys, tempfile, os

exe, mapf, linesf = sys.argv[1], sys.argv[2], sys.argv[3]
data = open(exe, 'rb').read()
assert data[:4] == b'\x7fELF' and data[4] == 2, 'not an ELF64'
e_entry, = struct.unpack_from('<Q', data, 24)
e_phoff, = struct.unpack_from('<Q', data, 32)
e_phentsize, e_phnum = struct.unpack_from('<HH', data, 54)
loads = []
for i in range(e_phnum):
    p_type, p_flags, p_offset, p_vaddr, p_paddr, p_filesz, p_memsz, p_align = struct.unpack_from('<IIQQQQQQ', data, e_phoff + i * e_phentsize)
    if p_type == 1:
        loads.append((p_vaddr, p_offset, p_filesz))
lines = open(mapf).read().split('\n')
assert lines[0] == 'nodemap 1', 'bad header'
tl = lines[1].split()
assert tl[0] == 'text'
t0, t1 = int(tl[1], 16), int(tl[2], 16)
ents = []
for l in lines[2:]:
    if not l:
        continue
    kind, idn, a, b = l.split()
    ents.append((kind, idn, int(a, 16), int(b, 16)))
errs = []
if t0 != e_entry:
    errs.append('text start %x is not the entry %x' % (t0, e_entry))
pos = t0
nodes = []
for kind, idn, a, b in ents:
    if a != pos:
        errs.append('gap or overlap at %x: range %s starts at %x' % (pos, kind, a))
    if b < a:
        errs.append('negative range %s %x' % (kind, a))
    pos = b
    if kind == 'node':
        nodes.append(int(idn))
if pos != t1:
    errs.append('ranges end at %x, text ends at %x' % (pos, t1))
if nodes != list(range(len(nodes))):
    errs.append('node indices are not 0..N-1 in order')
nl = sum(1 for l in open(linesf).read().split('\n') if l.strip())
if nl != len(nodes):
    errs.append('asm --lines has %d lines, the map %d nodes' % (nl, len(nodes)))
# file offsets: the text lies in one PT_LOAD segment, and within its file bytes
seg = [s for s in loads if s[0] <= t0 and t1 <= s[0] + s[2]]
if not seg:
    errs.append('text is not inside the file image of a PT_LOAD segment')
    text = b''
else:
    vaddr, off, _ = seg[0]
    fo0, fo1 = t0 - vaddr + off, t1 - vaddr + off
    text = data[fo0:fo1]
# instruction boundaries (objdump, raw x86-64 bytes)
tmp = tempfile.mkdtemp()
bf = os.path.join(tmp, 'text.bin')
open(bf, 'wb').write(text)
out = subprocess.run(['objdump', '-D', '-b', 'binary', '-m', 'i386:x86-64', '-M', 'intel', bf],
                     capture_output=True, text=True).stdout
starts = set()
bads = []
for l in out.split('\n'):
    if ':\t' in l:
        addr = l.split(':\t', 1)[0].strip()
        try:
            a = int(addr, 16)
        except ValueError:
            continue
        starts.add(a)
        if '(bad)' in l:
            bads.append(a)
# (objdump addresses are offsets from the text start). A node range whose ends are not instruction boundaries,
# or that holds undecodable bytes, embeds data: listed, not an error
embedded = []
for kind, idn, a, b in ents:
    if kind == 'node':
        if any((x != len(text) and x not in starts) for x in (a - t0, b - t0)) or any(a - t0 <= x < b - t0 for x in bads):
            embedded.append(idn)
bad = len(bads)
if embedded:
    print('note: node ranges with embedded data: %s' % ' '.join(embedded))
for e in errs[:20]:
    print('FAIL', e)
print('check: text %d bytes (%x..%x), %d ranges, %d nodes, %d undecodable bytes, %d nodes with embedded data%s' % (
    len(text), t0, t1, len(ents), len(nodes), bad, len(embedded), '' if not errs else ', %d errors' % len(errs)))
sys.exit(1 if errs else 0)
