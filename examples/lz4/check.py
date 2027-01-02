"""examples/lz4: the Rux decoder, called from C through the shared library and run as a program, gives what
LZ4_decompress_safe of liblz4 gives: the same bytes, or the same refusal."""
import ctypes
import ctypes.util
import random
import subprocess
import sys
import time

library, program = sys.argv[1], sys.argv[2]
rounds = int(sys.argv[3]) if len(sys.argv) > 3 else 20000

lz4 = ctypes.CDLL(ctypes.util.find_library("lz4") or "liblz4.so.1")
lz4.LZ4_versionString.restype = ctypes.c_char_p
for name, n in (("LZ4_compressBound", 1), ("LZ4_compress_default", 4), ("LZ4_compress_HC", 5), ("LZ4_decompress_safe", 4)):
    f = getattr(lz4, name)
    f.restype = ctypes.c_int
    f.argtypes = [ctypes.c_char_p if i < 2 and n > 1 else ctypes.c_int for i in range(n)]


class Result(ctypes.Structure):
    _fields_ = [("status", ctypes.c_int32), ("reserved", ctypes.c_uint32), ("value", ctypes.c_int64)]


call = ctypes.CDLL(library).rux_lz4_decompress
call.restype = Result
call.argtypes = [ctypes.c_char_p, ctypes.c_int64, ctypes.c_void_p, ctypes.c_int64]

PAD = 4096  # liblz4 may read a little past a broken block before it refuses it: zeros, not another object


def compress(data, level):
    out = ctypes.create_string_buffer(lz4.LZ4_compressBound(len(data)) + 1)
    if level:
        n = lz4.LZ4_compress_HC(data, out, len(data), len(out), level)
    else:
        n = lz4.LZ4_compress_default(data, out, len(data), len(out))
    assert n > 0
    return out.raw[:n]


def reference(block, cap):
    src = ctypes.create_string_buffer(block + bytes(PAD), len(block) + PAD)
    dst = ctypes.create_string_buffer(cap + PAD)
    n = lz4.LZ4_decompress_safe(src, dst, len(block), cap)
    return (-1, b"") if n < 0 else (n, dst.raw[:n])


def rux(block, cap):
    dst = ctypes.create_string_buffer(cap + 1)
    got = call(block, len(block), dst, cap)
    if got.status != 0:
        return ("status %d" % got.status, b"")
    return (-1, b"") if got.value < 0 else (got.value, dst.raw[: got.value])


def zero_offset(block):
    """True when a sequence of the block has the match offset 0, which the format does not allow."""
    i = 0
    while i < len(block):
        token = block[i]
        i += 1
        lit, ml = token >> 4, token & 15
        if lit == 15:
            while i < len(block):
                i += 1
                lit += block[i - 1]
                if block[i - 1] != 255:
                    break
        i += lit
        if i + 2 > len(block):
            return False
        if block[i] == 0 and block[i + 1] == 0:
            return True
        i += 2
        if ml == 15:
            while i < len(block):
                i += 1
                if block[i - 1] != 255:
                    break
    return False


def sample(r):
    kind = r.randrange(6)
    n = r.choice([0, 1, 4, 5, 12, 13, 17, 31, 63, 64, 65, 70, 100, 300, 1000, 5000, 70000])
    if kind == 0:
        return bytes(r.getrandbits(8) for _ in range(min(n, 5000)))
    if kind == 1:
        return bytes([r.randrange(3)]) * n
    if kind == 2:  # a short period: overlapping matches
        period = bytes(r.getrandbits(8) for _ in range(r.randrange(1, 10)))
        return (period * (n // len(period) + 1))[:n]
    if kind == 3:  # words
        words = [bytes(r.getrandbits(8) for _ in range(r.randrange(2, 12))) for _ in range(20)]
        return b"".join(r.choice(words) for _ in range(n // 6 + 1))[:n]
    if kind == 4:  # long literals, then long matches
        head = bytes(r.getrandbits(8) for _ in range(min(n, 3000)))
        return head + head[: len(head) // 2] * 3
    return bytes(r.randrange(2) for _ in range(min(n, 5000)))


def mutate(r, block):
    b = bytearray(block)
    for _ in range(r.choice([1, 1, 1, 2, 4])):
        kind = r.randrange(6)
        if kind == 0 and b:
            b[r.randrange(len(b))] = r.getrandbits(8)
        elif kind == 1 and b:
            b[r.randrange(len(b))] ^= 1 << r.randrange(8)
        elif kind == 2 and b:
            del b[r.randrange(len(b)) :]
        elif kind == 3:
            b += bytes(r.getrandbits(8) for _ in range(r.randrange(1, 20)))
        elif kind == 4 and b:
            at = r.randrange(len(b))
            del b[at : at + r.randrange(1, 8)]
        elif b:
            at = r.randrange(len(b))
            b[at:at] = bytes(r.choice([0, 15, 240, 255]) for _ in range(r.randrange(1, 4)))
    return bytes(b)


def length(n):
    """the token nibble and the extension bytes of a length"""
    if n < 15:
        return n, b""
    n -= 15
    return 15, b"\xff" * (n // 255) + bytes([n % 255])


def built(r):
    """A block made sequence by sequence, whose end keeps the rules of the format or breaks them by a few bytes: the
    three paths of liblz4 differ there. Returns the block and the number of bytes it decodes to."""
    out = 0
    block = bytearray()
    for _ in range(r.choice([0, 1, 1, 2, 3, 5, 9])):
        lit = r.choice([0, 1, 2, 5, 8, 12, 14, 15, 16, 20, 33, 60, 270])
        if out == 0 and lit == 0:
            lit = 1
        a, more = length(lit)
        ml = r.choice([4, 5, 8, 12, 17, 18, 19, 20, 24, 40, 80, 275])
        b, longer = length(ml - 4)
        block += bytes([a << 4 | b]) + more + bytes(r.getrandbits(8) for _ in range(lit))
        out += lit
        off = min(out, r.choice([1, 2, 3, 4, 7, 8, 9, 12, 16, 18, 40, out]))
        if r.randrange(200) == 0:
            off = out + 1
        block += bytes([off & 255, off >> 8]) + longer
        out += ml
    last = r.choice([0, 0, 1, 2, 3, 4, 5, 6, 7, 8, 11, 12, 13, 14, 15, 16, 30])
    a, more = length(last)
    block += bytes([a << 4 | r.choice([0, 0, 0, r.randrange(16)])]) + more + bytes(r.getrandbits(8) for _ in range(last))
    return bytes(block), out + last


bad = 0
total = 0
zeros = 0


def compare(block, cap, what):
    global bad, total, zeros
    total += 1
    want = reference(block, cap)
    got = rux(block, cap)
    if got != want:
        if want[0] >= 0 and got[0] == -1 and zero_offset(block):
            zeros += 1
            return
        bad += 1
        if bad <= 10:
            print("FAIL %s: cap %d, block %s: liblz4 %d, rux %s" % (what, cap, block[:80].hex(), want[0], got[0]))


r = random.Random(20270102)
blocks = []
for i in range(400):
    data = sample(r)
    for level in (0, 9):
        block = compress(data, level)
        blocks.append((data, block))
        for cap in (len(data), len(data) + r.randrange(1, 100), len(data) + 65536):
            compare(block, cap, "valid")
            if reference(block, cap) != (len(data), data):
                bad += 1
                print("FAIL reference on its own block, %d bytes" % len(data))
        if data:
            compare(block, r.randrange(len(data)), "short output")
valid = total

# broken blocks, and random bytes as blocks
short = [(d, b) for d, b in blocks if len(b) < 600]
for i in range(rounds):
    data, block = r.choice(short)
    cap = r.choice([len(data), len(data) + r.randrange(0, 80), len(data) + 200, r.randrange(0, 200)])
    compare(mutate(r, block), cap, "mutated")
for i in range(rounds // 2):
    block = bytes(r.choice([0, 1, 2, 3, 15, 16, 31, 64, 240, 241, 255, r.getrandbits(8)]) for _ in range(r.randrange(0, 40)))
    compare(block, r.choice([0, 1, 5, 12, 13, 16, 32, 33, 63, 64, 65, 100, 300, 1000]), "random")

# blocks built to end close to the limits, with the output limit close to their size
for i in range(rounds * 4):
    block, size = built(r)
    cap = max(0, size + r.choice([-6, -2, -1, 0, 0, 0, 1, 2, 3, 4, 5, 6, 7, 11, 12, 13, 17, 31, 32, 33, 63, 64, 65, 300]))
    if r.randrange(8) == 0:
        cap = r.choice([62, 63, 64, 65, 66, 96])
    if r.randrange(6) == 0:
        block = mutate(r, block)
    compare(block, cap, "built")

# the program (the proved build)
runs = 0
for data, block in blocks[::37] + [(b"", b"\x00")]:
    for b, cap in ((block, len(data)), (mutate(r, block), len(data) + 10)):
        out = subprocess.run([program, str(cap)], input=b, capture_output=True, timeout=60)
        want = reference(b, cap)
        runs += 1
        ok = out.returncode == (1 if want[0] < 0 else 0) and out.stdout == want[1]
        if not ok and not (out.returncode == 1 and zero_offset(b)):
            bad += 1
            print("FAIL program: cap %d, block %s: liblz4 %d, exit %d, %d bytes" % (cap, b[:80].hex(), want[0], out.returncode, len(out.stdout)))

words = [bytes(r.getrandbits(8) for _ in range(r.randrange(2, 12))) for _ in range(2000)]
big = b"".join(r.choice(words) for _ in range(700000))[:4000000]
block = compress(big, 0)
start = time.perf_counter()
got = rux(block, len(big))
mine = time.perf_counter() - start
start = time.perf_counter()
want = reference(block, len(big))
theirs = time.perf_counter() - start
if got != want or want[1] != big:
    bad += 1
    print("FAIL 4 MB")
print("4 MB: rux %.0f ms, liblz4 %.1f ms" % (mine * 1000, theirs * 1000))
print("lz4 (liblz4 %s): %d valid and %d broken blocks through the library, %d through the program, %d with offset 0 refused on purpose, %d wrong" % (lz4.LZ4_versionString().decode(), valid, total - valid, runs, zeros, bad))
sys.exit(1 if bad else 0)
