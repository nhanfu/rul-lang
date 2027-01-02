#!/usr/bin/env python3
# Random `asm fn` programs. Those the checker accepts are assembled with gcc and run on guard pages: a fault, a write
# beside a region or a lost callee-saved register is a hole in the checker.
# Usage (Linux x86-64, gcc): python3 rux/tests/asmsafe/fuzz/fuzz.py CHECKER SEED COUNT
#   CHECKER is the built rux/asmsafe.rux: rux/build/ruxc rux/asmsafe.rux /tmp/asmsafe
import random, subprocess, sys, re, os, shutil, tempfile

CHECKER = os.path.abspath(sys.argv[1])
SRC = os.path.dirname(os.path.abspath(__file__))
D = tempfile.mkdtemp()
NUM = ['rax', 'rcx', 'r8', 'r9', 'r10', 'r11']
R32 = {'rax': 'eax', 'rcx': 'ecx', 'rdx': 'edx', 'r8': 'r8d', 'r9': 'r9d', 'r10': 'r10d', 'r11': 'r11d',
       'rsi': 'esi', 'rdi': 'edi', 'rbx': 'ebx', 'r12': 'r12d'}
SIZES = {'u8': 1, 'u16': 2, 'u32': 4, 'u64': 8}
WORD = {1: 'byte', 2: 'word', 4: 'dword', 8: 'qword'}
JCC = ['je', 'jne', 'jb', 'jae', 'jbe', 'ja', 'jl', 'jge', 'jle', 'jg', 'js', 'jns']


class Prog:
    def __init__(self, rnd):
        self.r = rnd
        self.lines = []
        self.label = 0
        self.regions = []   # (name, reg, type, mut, minlen)
        self.nreg = None
        self.reqs = []
        self.table = None
        self.frame = 0
        self.pushed = []
        self.pending = []
        self.tops = []

    def lab(self):
        self.label += 1
        return '.L%d' % self.label

    def imm(self, small=False):
        r = self.r
        if small or r.random() < 0.7:
            return r.choice([0, 1, 1, 2, 3, 4, 7, 8, 15, 16, 31, 32, 63, 64])
        return r.choice([-1, -2, -8, -16, 100, 255, 256, 65535, 0x7fffffff, -0x80000000, 1000000])

    def reg(self, wide=None):
        x = self.r.choice(NUM)
        if wide is None:
            wide = self.r.random() < 0.5
        return x if wide else R32[x]

    def header(self):
        r = self.r
        regs = ['rdi', 'rsi', 'rdx']
        params = []
        k = 0
        for name in ['a', 'b'][:1 if r.random() < 0.7 else 2]:
            t = r.choice(list(SIZES))
            mut = r.random() < 0.5
            minlen = r.choice([0, 0, 1, 4, 8, 16, 64])
            self.regions.append((name, regs[k], t, mut, minlen))
            params.append('%s: %sarena %s' % (name, 'mut ' if mut else '', t))
            if minlen:
                self.reqs.append(r.choice(['len(%s) >= %d' % (name, minlen), '%d <= len(%s)' % (minlen, name)]))
            k += 1
        self.nreg = regs[k]
        params.append('n: i64')
        self.nbound = None
        x = r.random()
        if x < 0.5:
            self.reqs.append('0 <= n && n <= len(a)')
            self.nbound = 'len'
        elif x < 0.75:
            c = r.choice([1, 4, 8, 16])
            self.reqs.append('0 <= n && n < %d' % c)
            self.nbound = c
        if r.random() < 0.25:
            self.table = (r.choice([4, 8, 16, 64]), r.choice(list(SIZES)))
        return params

    def pointer(self):
        r = self.r
        c = [reg for (_, reg, _, _, _) in self.regions] + ['rbx', 'r12', 'rbp']
        if r.random() < 0.8:
            return r.choice(c[:len(self.regions)])
        return r.choice(c)

    def address(self, size):
        r = self.r
        base = self.pointer()
        s = base
        if r.random() < 0.75:
            idx = r.choice(NUM + [self.nreg])
            scale = r.choice([1, 1, 2, 4, 8, size])
            s += ' + %s*%d' % (idx, scale)
        if r.random() < 0.4:
            d = r.choice([1, 2, 4, 8, -1, -2, -4, -8, size, -size, 3 * size])
            s += ' + %d' % d if d >= 0 else ' - %d' % -d
        return '[%s]' % s

    def access(self):
        r = self.r
        size = r.choice([1, 1, 2, 4, 4, 8])
        mem = '%s %s' % (WORD[size], self.address(size))
        x = r.random()
        pick = r.choice(NUM)
        reg = {1: None, 2: None, 4: R32[pick], 8: pick}[size]
        if reg is None:
            if x < 0.5:
                return 'movzx %s, %s' % (R32[pick], mem)
            if x < 0.8:
                return 'mov %s, %d' % (mem, r.choice([0, 1, 127]))
            return 'add %s, %d' % (mem, 1)
        if x < 0.45:
            return 'mov %s, %s' % (reg, mem)
        if x < 0.55:
            return 'add %s, %s' % (reg, mem)
        if x < 0.75:
            return 'mov %s, %s' % (mem, reg)
        if x < 0.85:
            return '%s %s, %s' % (r.choice(['add', 'sub', 'xor', 'and', 'or']), mem, reg)
        if x < 0.9:
            return 'xchg %s, %s' % (mem, reg)
        return 'cmp %s, %s' % (reg, mem)

    def alu(self):
        r = self.r
        wide = r.random() < 0.5
        d = self.reg(wide)
        s = self.reg(wide)
        x = r.random()
        if x < 0.12:
            return 'mov %s, %d' % (d, self.imm())
        if x < 0.18:
            return 'mov %s, %s' % (d, s)
        if x < 0.23:
            q = self.nreg if wide else R32[self.nreg]
            return 'mov %s, %s' % (d, q)
        if x < 0.40:
            op = r.choice(['add', 'sub', 'and', 'or', 'xor', 'and', 'and', 'sub'])
            return '%s %s, %s' % (op, d, s if r.random() < 0.35 else self.imm())
        if x < 0.52:
            op = r.choice(['shl', 'shr', 'sar', 'shr', 'sar', 'rol', 'ror'])
            if r.random() < 0.1:
                return '%s %s, cl' % (op, d)
            return '%s %s, %d' % (op, d, r.choice([0, 1, 2, 3, 4, 8, 16, 28, 30, 31] + ([32, 60, 62, 63] if wide else [])))
        if x < 0.60:
            return '%s %s' % (r.choice(['inc', 'dec', 'neg', 'not', 'inc', 'dec']), d)
        if x < 0.66:
            return 'imul %s, %s' % (d, self.imm()) if r.random() < 0.6 else 'imul %s, %s, %d' % (d, s, self.imm())
        if x < 0.72:
            return 'xor %s, %s' % (d, d)
        if x < 0.80:
            a = r.choice(NUM)
            b = r.choice(NUM + [self.nreg])
            e = '%s + %s*%d' % (a, b, r.choice([1, 2, 4, 8]))
            if r.random() < 0.5:
                e += ' + %d' % r.choice([1, 4, 100])
            if r.random() < 0.3:
                e = '%s - %d' % (a, r.choice([1, 4, 100]))
            return 'lea %s, [%s]' % (d, e)
        if x < 0.86:
            p = r.choice(['rbx', 'r12', 'rbp'])
            q = self.pointer()
            f = r.random()
            if f < 0.4:
                return 'mov %s, %s' % (p, q)
            if f < 0.7:
                return 'lea %s, [%s + %s*%d]' % (p, q, r.choice(NUM + [self.nreg]), r.choice([1, 2, 4, 8]))
            if f < 0.85:
                return 'add %s, %s' % (p, r.choice([1, 2, 4, 8, self.nreg, 'rax']))
            return 'sub %s, %s' % (p, r.choice([1, 2, 4, q]))
        if x < 0.89 and self.table:
            return 'lea %s, [rel k]' % r.choice(['rbx', 'r12', 'rbp'])
        if x < 0.93:
            return 'xchg %s, %s' % (r.choice(NUM), r.choice(NUM))
        if x < 0.96:
            return 'bswap %s' % d
        return 'movzx %s, byte %s' % (R32[r.choice(NUM)], self.address(1))

    def guard(self, skip):
        r = self.r
        wide = r.random() < 0.5
        x = r.random()
        a = self.reg(wide)
        if x < 0.35:
            c = 'cmp %s, %d' % (a, self.imm())
        elif x < 0.55:
            c = 'cmp %s, %s' % (a, self.nreg if wide else R32[self.nreg])
        elif x < 0.65:
            c = 'cmp %s, %s' % (a, self.reg(wide))
        elif x < 0.72:
            c = 'test %s, %s' % (a, a)
        elif x < 0.80:
            c = '%s %s, %d' % (r.choice(['sub', 'add', 'and']), a, self.imm())
        elif x < 0.86:
            c = '%s %s' % (r.choice(['inc', 'dec']), a)
        elif x < 0.92:
            c = 'cmp %s, %s' % (self.pointer(), self.pointer())
        else:
            size = r.choice([4, 8])
            c = 'cmp %s %s, %d' % (WORD[size], self.address(size), self.imm())
        out = [c]
        if r.random() < 0.08:
            out.append(r.choice(['mov r11, 0', 'inc r10', 'shl r9, 0', 'shr eax, 0', 'not rax', 'bswap ecx']))
        out.append('%s %s' % (r.choice(JCC), skip))
        return out

    def bounded(self, depth):
        # narrow a register, do something to it, then use it as an index: what the checker has to follow
        r = self.r
        idx = r.choice(NUM)
        w = R32[idx]
        skip = self.lab()
        narrow = r.choice(['and %s, %d' % (r.choice([w, idx]), r.choice([1, 3, 7, 15, 63])),
                           'shr %s, %d' % (r.choice([w, idx]), r.choice([28, 29, 30, 31, 60, 61, 62, 63])),
                           'movzx %s, byte %s' % (w, self.address(1)),
                           'mov %s, %d' % (r.choice([w, idx]), self.imm(True)),
                           'mov %s, %s' % (w, R32[self.nreg]),
                           'mov %s, %d' % (w, r.choice([-1, -8, -0x80000000, 0x7fffffff, 0x80000000, 0xfffffff0, 0xffffffff])),
                           'mov %s, %d' % (w, r.choice([-1, -8, -0x80000000, 0x80000000, 0xfffffff0])),
                           'guard', 'guard', 'guard'])
        if narrow == 'guard':
            a = r.choice([w, idx])
            self.lines.append('cmp %s, %s' % (a, r.choice([str(r.choice([1, 2, 4, 8, 16, 64])), self.nreg if a == idx else R32[self.nreg]])))
            self.lines.append('%s %s' % (r.choice(['jae', 'jae', 'ja', 'jge', 'jg', 'jbe', 'jne', 'jl']), skip))
        else:
            self.lines.append(narrow)
        for _ in range(r.choice([0, 0, 1, 1, 2, 3])):
            a = r.choice([w, idx])
            op = r.choice(['add', 'sub', 'shl', 'shr', 'sar', 'sar', 'inc', 'dec', 'neg', 'imul', 'and', 'or', 'xor', 'mov', 'lea', 'not', 'rol'])
            if op in ('inc', 'dec', 'neg', 'not'):
                self.lines.append('%s %s' % (op, a))
            elif op in ('shl', 'shr', 'sar', 'rol'):
                self.lines.append('%s %s, %d' % (op, a, r.choice([0, 1, 2, 3, 28, 31])))
            elif op == 'mov':
                other = r.choice(NUM)
                self.lines.append('mov %s, %s' % (R32[other], w) if r.random() < 0.5 else 'mov %s, %s' % (other, idx))
                if r.random() < 0.7:
                    idx, w = other, R32[other]
            elif op == 'lea':
                other = r.choice(NUM)
                self.lines.append('lea %s, [%s + %s*%d + %d]' % (r.choice([other, R32[other]]), idx, r.choice(NUM), r.choice([1, 2, 4, 8]), r.choice([0, 1, 4])))
                idx, w = other, R32[other]
            else:
                self.lines.append('%s %s, %d' % (op, a, self.imm(r.random() < 0.6)))
        size = r.choice([1, 2, 4, 8])
        name, reg, t, mut, minlen = r.choice(self.regions)
        ad = '[%s + %s*%d]' % (reg, idx, r.choice([1, size, SIZES[t]]))
        if r.random() < 0.3:
            ad = ad[:-1] + ' %s %d]' % (r.choice(['+', '-']), r.choice([1, 2, 4, 8]))
        pick = R32[r.choice(NUM)]
        if size == 8:
            pick = [k for k, v in R32.items() if v == pick][0]
        if size < 4:
            self.lines.append('movzx %s, %s %s' % (R32[r.choice(NUM)], WORD[size], ad))
        elif mut and r.random() < 0.4:
            self.lines.append('mov %s %s, %s' % (WORD[size], ad, pick))
        else:
            self.lines.append('mov %s, %s %s' % (pick, WORD[size], ad))
        self.lines.append(skip + ':')

    def slot(self):
        r = self.r
        words = self.frame // 8 + len(self.pushed)
        if words == 0 or r.random() < 0.06:
            return r.choice([-8, self.frame, self.frame + 8 * len(self.pushed), 8, 0])
        return 8 * r.randrange(words)

    def stack(self):
        r = self.r
        x = r.random()
        c = self.slot()
        at = '[rsp + %d]' % c if c >= 0 else '[rsp - %d]' % -c
        reg = r.choice(NUM)
        ptr = r.choice([g for (_, g, _, _, _) in self.regions] + ['rbx', 'r12', self.nreg])
        if x < 0.14:
            self.lines.append('mov %s, %s' % (at, ptr))
        elif x < 0.28:
            # read a slot back and go through it
            q = r.choice(['rbx', 'r12', 'rbp', reg])
            self.lines.append('mov %s, %s' % (q, at))
            if r.random() < 0.7:
                idx = r.choice(NUM)
                skip = self.lab()
                self.lines.append('cmp %s, %d' % (idx, r.choice([1, 4, 8])))
                self.lines.append('jae %s' % skip)
                self.lines.append('mov %s, %s [%s + %s*%d]' % (R32[r.choice(NUM)], 'dword', q, idx, r.choice([1, 4])))
                self.lines.append(skip + ':')
        elif x < 0.38:
            idx = r.choice(NUM)
            self.lines.append('and %s, %d' % (R32[idx], r.choice([0, 1, 3, 7, 15, 31, 33])))
            size = r.choice([1, 2, 4, 8])
            ad = '%s [rsp + %s*%d + %d]' % (WORD[size], idx, size, r.choice([0, 0, 8, 16]))
            if size >= 4:
                pick = r.choice(['rax', 'r9', 'rdi']) if size == 8 else r.choice(['eax', 'r9d'])
                if r.random() < 0.6:
                    self.lines.append('mov %s, %s' % (ad, pick))
                else:
                    self.lines.append('mov %s, %s' % (pick, ad))
            else:
                self.lines.append('movzx eax, %s' % ad if r.random() < 0.5 else 'mov %s, %d' % (ad, r.choice([0, 1])))
        elif x < 0.50:
            a = r.choice(NUM + ['rbx', 'r12', 'rdi', 'rsi'])
            self.lines.append(r.choice(['push %s' % a, 'push %s' % a, 'push qword %s' % at, 'push %d' % self.imm()]))
            depth = self.frame
            self.frame += 8
            self.block(r.randint(0, 2), 2)
            self.frame = depth
            if r.random() < 0.95:
                self.lines.append('pop %s' % r.choice([a, a, a, reg, 'rbx']))
        elif x < 0.58:
            q = r.choice(['rbx', 'r12', 'rbp', reg])
            self.lines.append('lea %s, %s' % (q, at))
            self.lines.append(r.choice(['mov [%s], %s' % (q, ptr), 'mov %s, [%s]' % (reg, q), 'mov qword [%s + 8], 1' % q,
                                        'add [%s], %s' % (q, reg), 'xchg [%s], %s' % (q, reg)]))
        elif x < 0.64:
            self.lines.append(r.choice(['add rsp, %d', 'sub rsp, %d']) % r.choice([8, 8, 16]))
        elif x < 0.70:
            self.lines.append('mov %s %s, %s' % (r.choice(['dword', 'byte', 'word']), at, r.choice(['0', '1', '7'])))
        else:
            self.rep()

    def rep(self):
        r = self.r
        if r.random() < 0.6:
            return self.close_rep()
        size, suf = r.choice([(1, 'b'), (2, 'w'), (4, 'd'), (8, 'q')])
        def point(to):
            if r.random() < 0.35 and self.frame:
                c = self.slot()
                return 'lea %s, [rsp + %d]' % (to, max(c, 0))
            g = r.choice(self.regions)
            if r.random() < 0.2:
                return 'lea %s, [%s + %d]' % (to, g[1], r.choice([size, 1, 8]))
            return 'mov %s, %s' % (to, g[1])
        # the sources first: they live in the registers that are about to be set
        kind = r.choice(['movs', 'stos'])
        take = []
        if kind == 'movs':
            take.append(point('r10'))
        take.append(point('r11'))
        self.lines += take
        x = r.random()
        if x < 0.5:
            count = 'mov ecx, %d' % r.choice([0, 1, 2, 4, 8, 16, 64, 65])
        elif x < 0.75:
            count = 'mov rcx, %s' % self.nreg
        elif x < 0.85:
            count = 'lea rcx, [%s %s 1]' % (self.nreg, r.choice(['+', '-']))
        else:
            count = 'and ecx, %d' % r.choice([3, 7, 63])
        self.lines.append(count)
        if kind == 'movs':
            self.lines.append('mov rsi, r10')
        self.lines.append('mov rdi, r11')
        self.lines.append('rep %s%s' % (kind, suf))
        if r.random() < 0.3:
            self.lines.append('mov eax, dword [rdi %s]' % r.choice(['- 4', '+ 0', '- 8']))

    def close_rep(self):
        # a `rep` that fits, or misses by one element
        r = self.r
        name, reg, t, mut, minlen = r.choice(self.regions)
        size = SIZES[t]
        suf = {1: 'b', 2: 'w', 4: 'd', 8: 'q'}[size]
        room = self.frame // size
        stack = room and r.random() < 0.4
        off = r.choice([0, 0, 0, 1, -1])
        if stack:
            n = r.choice([room, room, room // 2, 1]) + r.choice([0, 0, 0, 1])
            if minlen:
                n = min(n, minlen + r.choice([0, 0, 1]))
        else:
            n = minlen
        if not stack and self.nbound == 'len' and name == 'a' and r.random() < 0.6:
            count = 'mov rcx, %s' % self.nreg if off == 0 else 'lea rcx, [%s %s 1]' % (self.nreg, '+' if off > 0 else '-')
        else:
            count = 'mov ecx, %d' % max(n + off, 0)
        kind = r.choice(['movs', 'stos'])
        here = 'lea r11, [rsp]' if stack else 'mov r11, %s' % reg
        if kind == 'movs':
            if stack and r.random() < 0.5:
                # out of the frame into a region
                self.lines += ['lea r10, [rsp]', 'mov r11, %s' % reg]
            else:
                other = r.choice(self.regions)[1]
                self.lines += ['mov r10, %s' % other, here]
            self.lines += [count, 'mov rsi, r10', 'mov rdi, r11']
        else:
            self.lines += [here, count, 'mov rdi, r11']
        self.lines.append('rep %s%s' % (kind, suf))

    def edge(self):
        # an index held against the very end of a region: the compare and the access differ by little or nothing
        r = self.r
        idx = r.choice(NUM + [self.nreg])
        name, reg, t, mut, minlen = r.choice(self.regions)
        skip = self.lab()
        size = SIZES[t]
        if minlen and r.random() < 0.5:
            bound = str(minlen + r.choice([-1, 0, 0, 0, 1]))
        else:
            bound = self.nreg
        low = r.random() < 0.2
        a = R32[idx] if r.random() < 0.3 and bound != self.nreg else idx
        self.lines.append('cmp %s, %s' % (a, bound))
        self.lines.append('%s %s' % (r.choice(['jae', 'jae', 'jae', 'ja', 'jge', 'jg', 'jbe', 'je']), skip))
        if low:
            self.lines.append('cmp %s, 0' % a)
            self.lines.append('%s %s' % (r.choice(['jl', 'jle']), skip))
        d = r.choice([0, 0, 0, 0, 1, -1, size, -size])
        acc = r.choice([size, size, size, min(8, 2 * size)])
        ad = '[%s + %s*%d%s]' % (reg, idx, size, '' if d == 0 else ' %s %d' % ('+' if d > 0 else '-', abs(d)))
        if acc < 4:
            self.lines.append('movzx eax, %s %s' % (WORD[acc], ad))
        elif mut and r.random() < 0.4:
            self.lines.append('mov %s %s, %s' % (WORD[acc], ad, 'eax' if acc == 4 else 'rax'))
        else:
            self.lines.append('mov %s, %s %s' % ('eax' if acc == 4 else 'rax', WORD[acc], ad))
        self.lines.append(skip + ':')

    def block(self, n, depth):
        r = self.r
        for _ in range(n):
            # jumps that do not nest: forward into any later place, or back to the head of an earlier loop
            if r.random() < 0.05:
                to = self.lab()
                self.lines += self.guard(to)
                self.pending.append(to)
            if self.pending and r.random() < 0.08:
                self.lines.append(self.pending.pop(r.randrange(len(self.pending))) + ':')
            if self.tops and r.random() < 0.03:
                self.lines += self.guard(r.choice(self.tops))
            x = r.random()
            if x < 0.18 and depth < 3:
                skip = self.lab()
                self.lines += self.guard(skip)
                self.block(r.randint(1, 3), depth + 1)
                self.lines.append(skip + ':')
            elif x < 0.28 and depth < 2:
                self.loop(depth)
            elif x < 0.40:
                self.bounded(depth)
            elif x < 0.50:
                self.edge()
            elif x < 0.72 and self.frame + 8 * len(self.pushed):
                self.stack()
            elif x < 0.74:
                self.rep()
            elif x < 0.58:
                self.lines.append(self.access())
            elif x < 0.62 and depth > 0:
                skip = self.lab()
                self.lines += self.guard(skip)
                self.lines.append(skip + ':')
            else:
                self.lines.append(self.alu())

    def loop(self, depth):
        r = self.r
        top, out = self.lab(), self.lab()
        c = r.choice(['rcx', 'r10', 'r11'])
        start = r.choice([0, 0, 0, 1, 2])
        self.lines.append('mov %s, %d' % (R32[c], start))
        bound = r.choice([self.nreg, self.nreg, str(r.choice([1, 4, 8, 16, 64]))])
        ptr = None
        if r.random() < 0.2:
            ptr = r.choice(['rbx', 'r12'])
            self.lines.append('mov %s, %s' % (ptr, self.regions[0][1]))
        inv = []
        bname = 'n' if bound == self.nreg else bound
        name = self.regions[0][0]
        inv.append(r.choice(['0 <= %s && %s <= %s' % (c, c, bname), '%s <= %s' % (c, bname), '0 <= %s' % c,
                             '%d <= %s && %s <= %s' % (start, c, c, bname), '%s < %s' % (c, bname),
                             '%s <= len(%s)' % (c, name), '0 <= %s && %s <= %s + 1' % (c, c, bname),
                             '0 <= %s && %s <= 64' % (c, c), '0 <= 0']))
        if ptr:
            inv.append(r.choice(['%s <= %s' % (name, ptr), '%s == %s + %s' % (ptr, name, c),
                                 '%s <= %s && %s <= %s + len(%s)' % (name, ptr, ptr, name, name)]))
        self.lines.append(top + ':')
        self.tops.append(top)
        self.lines.append('invariant ' + ' && '.join(inv))
        early = r.random() < 0.7
        if early:
            self.lines.append('cmp %s, %s' % (c, bound))
            self.lines.append('%s %s' % (r.choice(['jae', 'jge', 'ja', 'jg', 'je', 'jae', 'jae']), out))
        for _ in range(r.randint(1, 3)):
            y = r.random()
            if y < 0.55:
                size = r.choice([1, 2, 4, 8])
                base = ptr if ptr and r.random() < 0.6 else self.pointer()
                ad = '[%s + %s*%d]' % (base, c, r.choice([size, 1])) if base != ptr else '[%s]' % ptr
                w = '%s %s' % (WORD[size], ad)
                if y < 0.3 or size < 4:
                    self.lines.append('movzx eax, %s' % w if size < 4 else 'mov %s, %s' % ('eax' if size == 4 else 'rax', w))
                else:
                    self.lines.append('mov %s, %s' % (w, 'eax' if size == 4 else 'rax'))
            else:
                self.block(1, depth + 2)
        if ptr:
            self.lines.append('add %s, %d' % (ptr, r.choice([1, 2, 4, 8])))
        step = r.choice(['inc %s' % c, 'inc %s' % R32[c], 'add %s, 1' % c, 'add %s, 2' % R32[c]])
        self.lines.append(step)
        if early:
            self.lines.append('jmp %s' % top)
        else:
            self.lines.append('cmp %s, %s' % (c, bound))
            self.lines.append('%s %s' % (r.choice(['jb', 'jl', 'jne', 'jbe', 'jb']), top))
        self.lines.append(out + ':')

    def make(self, name):
        params = self.header()
        r = self.r
        if r.random() < 0.6:
            self.pushed = r.sample(['rbx', 'rbp', 'r12', 'r13'], r.randint(0, 3))
            self.lines += ['push %s' % p for p in self.pushed]
            n = r.choice([0, 8, 16, 32, 64, 264])
            if n:
                self.lines.append('sub rsp, %d' % n)
            self.frame = n
        frame = self.frame
        self.block(r.randint(2, 7), 0)
        self.lines += [l + ':' for l in self.pending]
        if frame:
            self.lines.append('add rsp, %d' % (frame if r.random() < 0.97 else frame - 8))
        self.lines += ['pop %s' % p for p in reversed(self.pushed)]
        text = ''
        if self.table:
            text += 'const k: arena %s[%d]\n' % (self.table[1], self.table[0])
        text += 'asm fn %s(%s)\n' % (name, ', '.join(params))
        if self.reqs:
            text += '  requires %s\n' % ' && '.join(self.reqs)
        text += '{\n' + ''.join('    %s\n' % l for l in self.lines) + '    ret\n}\n'
        return text


def gas(i, lines):
    out = []
    for l in lines:
        if l.startswith('invariant'):
            continue
        l = re.sub(r'\.L(\d+)', r'F%d_L\1' % i, l)
        l = re.sub(r'\b(byte|word|dword|qword) \[', r'\1 ptr [', l)
        l = re.sub(r'^lea (\w+), \[rel k\]$', r'mov \1, qword ptr [rip + ptr_k%d]' % i, l)
        out.append(l)
    return out


def driver(acc):
    asm = ['.intel_syntax noprefix', '.text']
    c = []
    for i, p in acc:
        asm.append('.globl f%d\nf%d:' % (i, i))
        asm += ['    ' + l if not l.endswith(':') else l for l in gas(i, p.lines)]
        asm.append('    ret')
        asm.append('.data\n.globl ptr_k%d\nptr_k%d: .quad 0\n.text' % (i, i))
        c.append('extern void f%d(void); extern void *ptr_k%d;' % (i, i))
    rows = []
    for i, p in acc:
        regs = (p.regions + [('', '', 'u8', False, 0)])[:2]
        flag = 1 if p.nbound == 'len' else 0
        cap = p.nbound if isinstance(p.nbound, int) else 0
        tab = p.table[0] * SIZES[p.table[1]] if p.table else 0
        rows.append('{ f%d, &ptr_k%d, %d, { %d, %d }, { %d, %d }, { %d, %d }, %d, %d, %d }' % (
            i, i, len(p.regions), SIZES[regs[0][2]], SIZES[regs[1][2]], int(regs[0][3]), int(regs[1][3]),
            regs[0][4], regs[1][4], flag, cap, tab))
    c.append('struct fun funs[] = {\n' + ',\n'.join(rows) + '\n};\nint nfuns = %d;' % len(rows))
    open(D + '/f.s', 'w').write('\n'.join(asm) + '\n')
    open(D + '/tab.inc', 'w').write('\n'.join(c) + '\n')


def main():
    seed0 = int(sys.argv[2])
    count = int(sys.argv[3])
    acc = []
    stats = {'accepted': 0, 'refused': 0, 'unreadable': 0}
    why = {}
    for i in range(count):
        p = Prog(random.Random(seed0 + i))
        src = p.make('f')
        q = subprocess.run([CHECKER], input=src, capture_output=True, text=True, timeout=60)
        if q.returncode == 0:
            acc.append((i, p))
            stats['accepted'] += 1
        elif q.returncode == 1:
            stats['refused'] += 1
            k = re.sub(r'.*line \d+: ', '', q.stderr.strip())[:30]
            why[k] = why.get(k, 0) + 1
        elif q.returncode == 2:
            stats['unreadable'] += 1
            if stats['unreadable'] < 3:
                print('unreadable seed', seed0 + i, q.stderr)
        else:
            print('CHECKER CRASH seed', seed0 + i, q.returncode, q.stderr)
    print(stats, sorted(why.items(), key=lambda x: -x[1])[:6])
    driver(acc)
    b = subprocess.run(['gcc', '-O1', '-no-pie', '-o', D + '/run', SRC + '/h.c', SRC + '/tramp.s', D + '/f.s', '-I' + D],
                       capture_output=True, text=True)
    if b.returncode:
        print(b.stderr[:2000])
        sys.exit(2)
    q = subprocess.run([D + "/run", str(seed0)], capture_output=True, text=True, timeout=1200)
    print(q.stdout[-3000:], q.stderr[-1000:], 'rc', q.returncode)
    for m in re.finditer(r'HOLE f(\d+)', q.stdout):
        i = int(m.group(1))
        print('--- seed', seed0 + i)
        print(Prog(random.Random(seed0 + i)).make('f'))
        break


try:
    main()
finally:
    shutil.rmtree(D)
