#!/usr/bin/env python3
# selfhost/golden/tier2/make_arena.py: write the fixed inputs of the Tier 2 goldens.
# For each n: arena/t2_sum_<n>.bin (n little-endian f64, from a 64-bit LCG, no RNG library) and
# programs/t2_sum_<n>.rul (one arena column, ReduceSum). Values have mixed magnitudes, so the
# order of the sum changes the result: Tier 2 (1024-element tiles) and Tier 0 (one pass) differ.
# Run from anywhere: python3 -I make_arena.py
import os
import struct

HERE = os.path.dirname(os.path.abspath(__file__))
MASK = (1 << 64) - 1


def column(n, seed):
    x = seed
    out = []
    for _ in range(n):
        x = (x * 6364136223846793005 + 1442695040888963407) & MASK
        u = (x >> 11) / float(1 << 53)  # [0, 1)
        e = (x >> 3) % 9 - 4  # exponent -4..4
        out.append((u - 0.5) * (10.0**e))
    return out


def main():
    os.makedirs(os.path.join(HERE, "arena"), exist_ok=True)
    os.makedirs(os.path.join(HERE, "programs"), exist_ok=True)
    for n, seed in [(1025, 11), (2053, 7), (4099, 5), (8191, 3)]:
        with open(os.path.join(HERE, "arena", f"t2_sum_{n}.bin"), "wb") as f:
            for v in column(n, seed):
                f.write(struct.pack("<d", v))
        src = f"arena 0 len={n} lane=f64x8\nnode $a = ArenaInput f64x8 a=0\nnode $s = ReduceSum f64x1 a=$a\noutput $s\n"
        with open(os.path.join(HERE, "programs", f"t2_sum_{n}.rul"), "w") as f:
            f.write(src)


if __name__ == "__main__":
    main()
