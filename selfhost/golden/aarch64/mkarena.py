#!/usr/bin/env python3
# selfhost/golden/aarch64/mkarena.py DIR: writes the f64 arena inputs of the AArch64 cases into DIR/arena/
# (a16.bin: 16 values, a8.bin: the first 8 of them). The values come from a fixed 64-bit LCG (no oracle
# synthetic data), so every run of check_aarch64.sh gets the same bytes. Run by check_aarch64.sh.
import os, struct, sys
N = 16
STATE = 20260704
def values():
    s = STATE
    out = []
    for _ in range(N):
        s = (s * 6364136223846793005 + 1442695040888963407) & 0xFFFFFFFFFFFFFFFF
        u = (s >> 11) / float(1 << 53)
        out.append(-1000.0 + 2000.0 * u)
    return out
d = os.path.join(sys.argv[1], 'arena')
os.makedirs(d, exist_ok=True)
v = values()
with open(os.path.join(d, 'a16.bin'), 'wb') as f:
    f.write(b''.join(struct.pack('<d', x) for x in v))
with open(os.path.join(d, 'a8.bin'), 'wb') as f:
    f.write(b''.join(struct.pack('<d', x) for x in v[:8]))
