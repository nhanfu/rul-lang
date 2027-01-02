"""examples/crc32: the Rux crc32, called from C through the shared library and run as a program, gives what zlib gives."""
import ctypes
import os
import random
import subprocess
import sys
import time
import zlib

library, program = sys.argv[1], sys.argv[2]


class Result(ctypes.Structure):
    _fields_ = [("status", ctypes.c_int32), ("reserved", ctypes.c_uint32), ("value", ctypes.c_int64)]


call = ctypes.CDLL(library).rux_crc32
call.restype = Result
call.argtypes = [ctypes.c_char_p, ctypes.c_int64, ctypes.c_int64]

random.seed(20270102)
cases = [b"", b"a", b"abc", bytes(256), bytes(range(256)) * 300]
cases += [os.urandom(0) + bytes(random.getrandbits(8) for _ in range(random.choice([1, 7, 64, 1000, 65537]))) for _ in range(60)]
bad = 0
for data in cases:
    start = random.choice([0, zlib.crc32(b"seed")])
    got = call(data, len(data), start)
    if got.status != 0 or got.value != zlib.crc32(data, start):
        bad += 1
        print("FAIL library, %d bytes: status %d, %d" % (len(data), got.status, got.value))
for data in cases[:12]:
    out = subprocess.run([program], input=data, capture_output=True, timeout=60)
    if out.returncode != 0 or out.stdout.decode().strip() != str(zlib.crc32(data)):
        bad += 1
        print("FAIL program, %d bytes: exit %d, %r" % (len(data), out.returncode, out.stdout[:40]))
big = os.urandom(1000000)
start = time.perf_counter()
value = call(big, len(big), 0).value
rux = time.perf_counter() - start
start = time.perf_counter()
want = zlib.crc32(big)
c = time.perf_counter() - start
if value != want:
    bad += 1
    print("FAIL library, 1 MB")
print("1 MB: rux %.0f ms, zlib %.1f ms" % (rux * 1000, c * 1000))
print("crc32: %d cases, %d wrong" % (len(cases) + 13, bad))
sys.exit(1 if bad else 0)
