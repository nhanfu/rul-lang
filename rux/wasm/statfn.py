#!/usr/bin/env python3
"""Assembles the body of the stat function that wasm.rux writes into a module that uses SysStat.

Prints the hex text of the data string D_STAT in wasm.rux (the body with its size in front).
Run it after a change and paste the line: python3 -I rux/wasm/statfn.py

stat(fd i64, path i32, len i64, flags i64, out i32, isfd i32) -> i64. The call site has already
checked the path slice and the eight words at `out` (trap 71).

Types and imports it needs (wasm.rux adds them only for a program with SysStat):
  import 8  path_filestat_get(fd i32, lookupflags i32, path i32, len i32, buf i32) -> i32
  import 9  fd_filestat_get(fd i32, buf i32) -> i32

WASI preview1 has no permission bits, uid or gid: the mode has the file type of the host and the
permissions 644 (755 for a directory, 777 for a link), and word 7 (uid << 32 | gid) is 0.
"""

BUF = 8208       # TMP: 64 bytes of scratch for the WASI filestat struct
ERRTAB = 8336    # the errno table of wasm.rux
VFD = 16         # the table of open descriptors, 8 bytes each
PATH_STAT, FD_STAT = 8, 9

FD, PATH, LEN, FLAGS, OUT, ISFD = range(6)
I, W = 6, 7      # locals: i (i64), wfd (i64)


def uleb(n):
    out = []
    while True:
        b = n & 127
        n >>= 7
        out.append(b | (128 if n else 0))
        if not n:
            return out


def sleb(n):
    out = []
    while True:
        b = n & 127
        n >>= 7
        done = (n == 0 and not b & 64) or (n == -1 and b & 64)
        out.append(b if done else b | 128)
        if done:
            return out


def i32c(n): return [0x41] + sleb(n)
def i64c(n): return [0x42] + sleb(n)
def get(x): return [0x20] + uleb(x)
def put(x): return [0x21] + uleb(x)
def call(f): return [0x10] + uleb(f)
def load64(off): return i32c(BUF) + [0x29, 3] + uleb(off)
def ret(v): return i64c(v) + [0x0F]
def when(cond, body): return cond + [0x04, 0x40] + body + [0x0B]


# i64 comparisons, each leaving an i32
EQ, NE, LTS, GTS, LES, GES = 0x51, 0x52, 0x53, 0x55, 0x57, 0x59
I64_AND, I64_ADD, I64_MUL, I64_DIVU, I64_REMU = 0x83, 0x7C, 0x7E, 0x80, 0x82
I32_NE, I32_AND, I32_OR, I32_ADD = 0x47, 0x71, 0x72, 0x6A
WRAP, EXTU = 0xA7, 0xAD


def err_return():
    # [errno i32] -> if not 0, return -(Linux errno)
    c = [0x22] + uleb(ISFD)                                          # local.tee (reused as scratch)
    c += [0x04, 0x40]
    c += i32c(ERRTAB) + get(ISFD) + [I32_ADD, 0x2D, 0, 0, EXTU]      # i32.load8_u
    c += i64c(-1) + [I64_MUL, 0x0F, 0x0B]
    return c


def mode_of(ftype, mode, rest):
    # select: filetype == ftype ? mode : rest
    return i64c(mode) + rest + i32c(BUF) + [0x2D, 0] + uleb(16) + i32c(ftype) + [0x46, 0x1B]


def body():
    c = []
    # ---- fstat form
    f = when(get(FLAGS) + i64c(0) + [NE], ret(-22))
    f += when(get(FD) + i64c(3) + [LTS], ret(-9))
    f += when(get(FD) + i64c(1024) + [GES], ret(-9))
    f += get(FD) + i64c(8) + [I64_MUL] + i64c(VFD) + [I64_ADD, WRAP, 0x29, 3, 0] + put(W)
    f += when(get(W) + [0x50], ret(-9))                              # i64.eqz
    f += get(W) + [WRAP] + i32c(BUF) + call(FD_STAT)
    # ---- path form
    p = when(get(FLAGS) + i64c(-257) + [I64_AND] + i64c(0) + [NE], ret(-22))
    p += when(get(LEN) + [0x50], ret(-2))
    p += when(get(LEN) + i64c(4096) + [GES], ret(-36))
    # a NUL byte in the path is -22
    p += i64c(0) + put(I) + [0x03, 0x40]                             # loop
    p += get(PATH) + get(I) + [WRAP, I32_ADD, 0x2D, 0, 0, 0x45, 0x04, 0x40] + ret(-22) + [0x0B]
    p += get(I) + i64c(1) + [I64_ADD, 0x22] + uleb(I) + get(LEN) + [LTS, 0x0D, 0, 0x0B]
    # dirfd: an absolute path or AT_FDCWD use the preopen
    p += i64c(3) + put(W)
    rel = get(FD) + i64c(-100) + [NE] + get(PATH) + [0x2D, 0, 0] + i32c(47) + [I32_NE, I32_AND]
    d = when(get(FD) + i64c(0) + [LTS], ret(-9))
    d += when(get(FD) + i64c(3) + [LTS], ret(-20))
    d += when(get(FD) + i64c(1024) + [GES], ret(-9))
    d += get(FD) + i64c(8) + [I64_MUL] + i64c(VFD) + [I64_ADD, WRAP, 0x29, 3, 0] + put(W)
    d += when(get(W) + [0x50], ret(-9))
    p += when(rel, d)
    # lookupflags: follow a link (1) unless AT_SYMLINK_NOFOLLOW (256)
    p += get(W) + [WRAP] + get(FLAGS) + [0x50] + get(PATH) + get(LEN) + [WRAP] + i32c(BUF) + call(PATH_STAT)
    c += get(ISFD) + [0x04, 0x7F] + f + [0x05] + p + [0x0B]          # if (result i32) ... else ... end
    c += err_return()
    # ---- the eight words
    def store(k, value):
        return get(OUT) + value + [0x37, 3] + uleb(8 * k)
    c += store(0, load64(32))                                        # size
    mode = i64c(0o10644)                                             # a pipe or unknown
    for ftype, m in ((1, 0o60660), (2, 0o20620), (3, 0o40755), (4, 0o100644), (5, 0o140755),
                     (6, 0o140755), (7, 0o120777)):
        mode = mode_of(ftype, m, mode)
    c += store(1, mode)
    c += store(2, load64(48) + i64c(10 ** 9) + [I64_DIVU])           # mtime
    c += store(3, load64(48) + i64c(10 ** 9) + [I64_REMU])           # mtime_nsec
    c += store(4, load64(8))                                         # ino
    c += store(5, load64(0))                                         # dev
    c += store(6, load64(24))                                        # nlink
    c += store(7, i64c(0))                                           # uid << 32 | gid
    c += i64c(0)
    full = [1, 2, 0x7E] + c + [0x0B]                                 # one group: 2 locals of i64
    return uleb(len(full)) + full


print('D_STAT = hex "%s"' % bytes(body()).hex())
print("K_STAT_LEN = %d" % len(body()))
