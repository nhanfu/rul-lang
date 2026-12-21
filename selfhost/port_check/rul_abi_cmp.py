# selfhost/port_check/rul_abi_cmp.py OLD.so NEW.so FUNC: differential check of a C-ABI export with two i64 arguments.
# Calls FUNC(x, y) in both shared objects over a grid of boundary values and compares the rul_abi_result_t
# (status, reserved, bits). Prints the count of same and different calls; exits 1 when any call differs.
# Used for the examples/desktop_host plugins (the old build is the .rul at the commit before the port).
import ctypes, itertools, sys

class R(ctypes.Structure):
    _fields_ = [("status", ctypes.c_int32), ("reserved", ctypes.c_uint32), ("bits", ctypes.c_uint64)]

def load(path, name):
    f = getattr(ctypes.CDLL(path), name)
    f.restype = R
    f.argtypes = [ctypes.c_int64, ctypes.c_int64]
    return f

if len(sys.argv) != 4:
    sys.exit("usage: rul_abi_cmp.py OLD.so NEW.so FUNC")
a, b = load(sys.argv[1], sys.argv[3]), load(sys.argv[2], sys.argv[3])
vals = [-2**63, -2**40, -100, -7, -5, -3, -2, -1, 0, 1, 2, 3, 4, 5, 6, 7, 100, 12345, 2**40, 2**62, 2**63 - 1]
n = same = 0
for x, y in itertools.product(vals, vals):
    ra, rb = a(x, y), b(x, y)
    n += 1
    if (ra.status, ra.reserved, ra.bits) == (rb.status, rb.reserved, rb.bits):
        same += 1
    else:
        print("DIFF", x, y, (ra.status, ra.bits), (rb.status, rb.bits))
print(f"{sys.argv[3]}: {same} same, {n - same} different of {n}")
sys.exit(0 if same == n else 1)
