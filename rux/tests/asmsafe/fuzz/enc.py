#!/usr/bin/env python3
# The encoder of asmsafe against GNU as: random instructions of every form, both disassembled with objdump.
# Usage (Linux x86-64, binutils): python3 rux/tests/asmsafe/fuzz/enc.py CHECKER SEED COUNT
import random, subprocess, sys, re, os, tempfile

R64 = 'rax rcx rdx rbx rsp rbp rsi rdi r8 r9 r10 r11 r12 r13 r14 r15'.split()
R32 = 'eax ecx edx ebx esp ebp esi edi r8d r9d r10d r11d r12d r13d r14d r15d'.split()
R16 = 'ax cx dx bx sp bp si di r8w r9w r10w r11w r12w r13w r14w r15w'.split()
R8 = 'al cl dl bl spl bpl sil dil r8b r9b r10b r11b r12b r13b r14b r15b'.split()
HIGH = 'ah ch dh bh'.split()
REGS = {1: R8, 2: R16, 4: R32, 8: R64}
WORD = {1: 'byte', 2: 'word', 4: 'dword', 8: 'qword'}
JCC = 'je jne jz jnz jb jc jnae jae jnb jnc jbe jna ja jnbe jl jnge jge jnl jle jng jg jnle js jns jmp'.split()


def reg(r, size, high=True):
    if size == 1 and high and r.random() < 0.15:
        return r.choice(HIGH)
    i = r.choice([0, 1, 2, 3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 0])
    return REGS[size][i]


def disp(r):
    return r.choice([0, 0, 1, -1, 8, 127, -128, 128, -129, 1000, -1000, 0x12345678 % 0x40000000, -0x40000000, 0x40000000])


def mem(r):
    base = r.choice(R64)
    parts = [base]
    x = r.random()
    if x < 0.1:
        parts = ['%s*%d' % (r.choice([g for g in R64 if g != 'rsp']), r.choice([1, 2, 4, 8]))]
        if parts[0].endswith('*1'):
            parts = ['%s*2' % parts[0][:-2]]
    elif x < 0.65:
        parts.append('%s*%d' % (r.choice([g for g in R64 if g != 'rsp']), r.choice([1, 2, 4, 8])))
    d = disp(r)
    s = ' + '.join(parts)
    if d:
        s += ' + %d' % d if d > 0 else ' - %d' % -d
    return '[%s]' % s


def imm(r, size):
    if r.random() < 0.5:
        return r.choice([0, 1, -1, 2, 127, -128])
    if size == 1:
        return r.randrange(-128, 256)
    if size == 2:
        return r.randrange(-32768, 65536)
    if size == 4:
        return r.choice([r.randrange(-2**31, 2**32), 128, -129, 255, 0xffffffff])
    return r.choice([r.randrange(-2**31, 2**31), 128, -129, 0x7fffffff, -0x80000000])


def instruction(r):
    size = r.choice([1, 2, 4, 8, 4, 8])
    big = r.choice([4, 8])
    m = r.choice(['mov', 'mov', 'movzx', 'lea', 'add', 'sub', 'and', 'or', 'xor', 'cmp', 'test', 'not', 'neg', 'inc', 'dec',
                  'shl', 'shr', 'sar', 'rol', 'ror', 'imul', 'bswap', 'xchg', 'nop', 'push', 'pop', 'jcc', 'rep'])
    no_rex = lambda s: s
    if m in ('mov', 'add', 'sub', 'and', 'or', 'xor', 'cmp', 'test'):
        f = r.choice(['rr', 'rm', 'mr', 'ri', 'mi'])
        a = reg(r, size)
        b = reg(r, size)
        if size == 1 and (a in HIGH or b in HIGH):
            # ah..bh cannot go with a register or address that needs REX
            low = ['al', 'cl', 'dl', 'bl'] + HIGH
            a, b = r.choice(low), r.choice(low)
            if f in ('rm', 'mr'):
                a = r.choice(HIGH)
                return '%s %s, [rbx + rsi*2 + 5]' % (m, a) if f == 'rm' else '%s [rbx + rsi*2 + 5], %s' % (m, a)
        if f == 'rr':
            return '%s %s, %s' % (m, a, b)
        if f == 'rm':
            return '%s %s, %s %s' % (m, a, WORD[size], mem(r))
        if f == 'mr':
            return '%s %s %s, %s' % (m, WORD[size], mem(r), a)
        v = imm(r, size)
        if m == 'mov' and size == 8 and f == 'ri' and r.random() < 0.5:
            v = r.choice([0x100000000, -0x80000001, 0x123456789abc, 0xffffffff, 0x80000000])
        if f == 'ri':
            return '%s %s, %d' % (m, a, v)
        return '%s %s %s, %d' % (m, WORD[size], mem(r), v)
    if m == 'movzx':
        src = r.choice([1, 2])
        if r.random() < 0.5:
            return 'movzx %s, %s %s' % (reg(r, big), WORD[src], mem(r))
        return 'movzx %s, %s' % (reg(r, big), reg(r, src, False))
    if m == 'lea':
        return 'lea %s, %s' % (reg(r, big), mem(r))
    if m in ('not', 'neg', 'inc', 'dec'):
        if r.random() < 0.5:
            return '%s %s' % (m, reg(r, size))
        return '%s %s %s' % (m, WORD[size], mem(r))
    if m in ('shl', 'shr', 'sar', 'rol', 'ror'):
        to = reg(r, size, False) if r.random() < 0.5 else '%s %s' % (WORD[size], mem(r))
        return r.choice(['%s %s' % (m, to), '%s %s, cl' % (m, to), '%s %s, %d' % (m, to, r.choice([0, 1, 2, 31, 63]))])
    if m == 'imul':
        size = r.choice([2, 4, 8])
        d = reg(r, size)
        s = reg(r, size) if r.random() < 0.5 else '%s %s' % (WORD[size], mem(r))
        return r.choice(['imul %s, %s' % (d, s), 'imul %s, %d' % (d, imm(r, size)), 'imul %s, %s, %d' % (d, s, imm(r, size))])
    if m == 'bswap':
        return 'bswap %s' % reg(r, big)
    if m == 'xchg':
        a = reg(r, size, False)
        if r.random() < 0.5:
            return 'xchg %s, %s' % (a, reg(r, size, False))
        return r.choice(['xchg %s, %s %s' % (a, WORD[size], mem(r)), 'xchg %s %s, %s' % (WORD[size], mem(r), a)])
    if m == 'nop':
        return 'nop'
    if m == 'push':
        return r.choice(['push %s' % reg(r, 8), 'push %d' % imm(r, 8), 'push qword %s' % mem(r)])
    if m == 'pop':
        return 'pop %s' % reg(r, 8)
    if m == 'jcc':
        return '%s .L%d' % (r.choice(JCC), r.randrange(4))
    return 'rep %s%s' % (r.choice(['movs', 'stos']), r.choice('bwdq'))


def program(seed):
    r = random.Random(seed)
    lines = [instruction(r) for _ in range(40)]
    for k in range(4):
        lines.insert(r.randrange(len(lines) + 1), '.L%d:' % k)
    return lines + ['ret']


def listing(source, d, name):
    open(os.path.join(d, name + '.s'), 'w').write(source)
    p = subprocess.run(['as', '--64', '-o', os.path.join(d, name + '.o'), os.path.join(d, name + '.s')], capture_output=True, text=True)
    if p.returncode:
        raise SystemExit('as: ' + p.stderr[:600])
    out = subprocess.run(['objdump', '-d', '-M', 'intel', '--no-show-raw-insn', os.path.join(d, name + '.o')],
                         capture_output=True, text=True, check=True).stdout
    rows = []
    for l in out.split('\n'):
        m = re.match(r'\s*([0-9a-f]+):\s+(\S.*)$', l)
        if m:
            rows.append((int(m.group(1), 16), ' '.join(m.group(2).split('#')[0].split())))
    at = {a: i for i, (a, _) in enumerate(rows)}
    at[(rows[-1][0] + 1) if rows else 0] = len(rows)
    res = []
    for a, t in rows:
        m = re.match(r'(j\w+) (?:0x)?([0-9a-f]+)(?: <.*)?$', t)
        if m:
            t = '%s #%d' % (m.group(1), at.get(int(m.group(2), 16), -1))
        t = t.replace(',0x1', ',1') if re.match(r'(shl|shr|sar|rol|ror) ', t) else t
        if t.startswith('xchg '):
            t = 'xchg ' + ','.join(sorted(t[5:].split(',')))
        # as writes `xchg rax, rax` as the one-byte nop: the same operation
        res.append('nop' if t == 'xchg rax,rax' else t)
    return res


def main():
    checker, seed0, count = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
    d = tempfile.mkdtemp()
    bad = total = 0
    for seed in range(seed0, seed0 + count):
        lines = program(seed)
        src = 'asm fn f(n: i64)\n{\n' + ''.join('    %s\n' % l for l in lines) + '}\n'
        p = subprocess.run([checker, 'a', 'b'], input=src, capture_output=True, text=True, timeout=60)
        out = p.stdout.strip().split('\n')
        code = out[-1] if out and re.fullmatch(r'[0-9a-f]+', out[-1]) else None
        if code is None:
            print('seed', seed, 'no code:', p.returncode, p.stderr.strip(), out[:3])
            bad += 1
        else:
            gas = []
            for l in lines:
                l = re.sub(r'\.L(\d+)', r'L\1', l)
                l = re.sub(r'\b(byte|word|dword|qword) \[', r'\1 ptr [', l)
                gas.append(l)
            want = listing('.intel_syntax noprefix\n' + '\n'.join(gas) + '\n', d, 'gas')
            have = listing('.byte ' + ','.join('0x' + code[i:i + 2] for i in range(0, len(code), 2)) + '\n', d, 'own')
            total += len(want)
            if want != have:
                bad += 1
                for i, (w, h) in enumerate(zip(want + [''] * 3, have + [''] * 3)):
                    if w != h:
                        print('seed', seed, 'instruction', i, 'gas:', w, '| asmsafe:', h)
                        break
        if bad > 5:
            break
    print('encoder: %d programs, %d instructions, %d differ' % (seed - seed0 + 1, total, bad))
    sys.exit(1 if bad else 0)


main()
