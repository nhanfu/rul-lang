#!/usr/bin/env python3
# selfhost/golden/tier2/tolbits.py WANT GOT REL: exit 0 when the two result files (one line each, 16 hex
# digits of an f64, `0x` optional) are bit-identical, or both are numbers with |got - want| <= REL * |want|.
# A NaN never matches a number here (the NaN payload is not golden). Used by check_tier2.sh for the rows
# of tolerance.txt (Ln and Exp: the Tier 2 executor uses its own ln and exp, not glibc's).
import struct
import sys

def bits_of(path):
    h = open(path).read().strip()
    if h.startswith("0x"):
        h = h[2:]
    if len(h) != 16:
        sys.exit(1)
    return int(h, 16)

def val(b):
    return struct.unpack("<d", struct.pack("<Q", b))[0]

want_b = bits_of(sys.argv[1])
got_b = bits_of(sys.argv[2])
rel = float(sys.argv[3])
if want_b == got_b:
    sys.exit(0)
w = val(want_b)
g = val(got_b)
if w != w or g != g:
    sys.exit(1)
sys.exit(0 if abs(g - w) <= rel * abs(w) else 1)
