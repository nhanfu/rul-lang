#!/usr/bin/env python3
# selfhost/golden/aarch64/tolcmp.py WANT GOT REL: exit 0 when GOT and WANT have the same length (a multiple of 8)
# and every 8-byte little-endian f64 of GOT is bit-identical to WANT or within REL relative error of it
# (|got - want| <= REL * |want|). Used by check_aarch64.sh and aarch64_ci_run.sh for the rows in tolerance.txt.
import struct, sys
want = open(sys.argv[1], 'rb').read()
got = open(sys.argv[2], 'rb').read()
rel = float(sys.argv[3])
if len(want) != len(got) or len(want) % 8 != 0:
    sys.exit(1)
for i in range(0, len(want), 8):
    w = struct.unpack('<d', want[i:i + 8])[0]
    g = struct.unpack('<d', got[i:i + 8])[0]
    if want[i:i + 8] == got[i:i + 8]:
        continue
    if w != w or g != g or abs(g - w) > rel * abs(w):
        sys.exit(1)
