#!/usr/bin/env python3
# selfhost/golden/tier2/make_arena.py: write the fixed inputs of the Tier 2 goldens.
# For each case: programs/<name>.rul (oracle source) and arena/<name>.bin, the arena data file the
# Rul executor reads (its arenas back to back, little-endian f64, in arena id order). Values come
# from a 64-bit LCG (no RNG library), so the same bytes are written on every run. Values have mixed
# magnitudes, so the order of the sum changes the result: Tier 2 (1024-element tiles) and Tier 0
# (one pass) differ. The .bits goldens are made by make_bits.py from the oracle, never here.
# Run from anywhere: python3 -I make_arena.py
import os
import struct

HERE = os.path.dirname(os.path.abspath(__file__))
MASK = (1 << 64) - 1
TILE = 1024


class Lcg:
    def __init__(self, seed):
        self.x = seed

    def next_u(self):
        self.x = (self.x * 6364136223846793005 + 1442695040888963407) & MASK
        return (self.x >> 11) / float(1 << 53)  # [0, 1)

    def next_e(self):
        # the exponent of the draw just made by next_u (bits 3..11 of the state)
        return (self.x >> 3) % 9 - 4  # exponent -4..4


def column(n, seed):
    g = Lcg(seed)
    out = []
    for _ in range(n):
        u = g.next_u()
        e = g.next_e()
        out.append((u - 0.5) * (10.0**e))
    return out


def small_column(n, seed, scale):
    g = Lcg(seed)
    return [(g.next_u() - 0.5) * scale for _ in range(n)]


def clustered(n, seed, small_tiles):
    # tiles listed in small_tiles hold values in [-1, 1); the others are a wide column
    wide = column(n, seed)
    small = small_column(n, seed + 1000, 2.0)
    out = []
    for i in range(n):
        out.append(small[i] if (i // TILE) in small_tiles else wide[i])
    return out


def arena_decl(arenas):
    return "".join(f"arena {k} len={n} lane=f64x8\n" for k, n in enumerate(arenas))


def program(arenas, body):
    # body: the `node` lines and the final `output` line
    return arena_decl(arenas) + "".join(line + "\n" for line in body)


def cases():
    """name -> (arena lengths, [column per arena], program text)"""
    c = {}
    # stage 2: elementwise
    n = 1025
    c["t2_ew_1025"] = ([n, n], [column(n, 13), column(n, 17)], program([n, n], [
        "node $a = ArenaInput f64x8 a=0",
        "node $b = ArenaInput f64x8 a=1",
        "node $c = ConstF64 f64x1 const=1.5",
        "node $p = Mul f64x8 a=$a b=$b",
        "node $q = Add f64x8 a=$p b=$c",
        "node $r = Sub f64x8 a=$q b=$a",
        "node $d = Div f64x8 a=$r b=$c",
        "node $s = ReduceSum f64x1 a=$d",
        "output $s"]))
    n = 2053
    c["t2_ew_2053"] = ([n, n], [column(n, 7), column(n, 5)], program([n, n], [
        "node $a = ArenaInput f64x8 a=0",
        "node $b = ArenaInput f64x8 a=1",
        "node $f = ConstF64 f64x1 const=4.0",
        "node $mn = Min f64x8 a=$a b=$b",
        "node $mx = Max f64x8 a=$a b=$b",
        "node $t = Sub f64x8 a=$mx b=$mn",
        "node $u = Div f64x8 a=$t b=$f",
        "node $v = Add f64x8 a=$u b=$mn",
        "node $s = ReduceSum f64x1 a=$v",
        "output $s"]))
    n = 1000
    c["t2_ew_1000"] = ([n, n], [column(n, 23), column(n, 29)], program([n, n], [
        "node $a = ArenaInput f64x8 a=0",
        "node $b = ArenaInput f64x8 a=1",
        "node $p = Mul f64x8 a=$a b=$b",
        "node $s = ReduceSum f64x1 a=$p",
        "output $s"]))
    # stage 2: compares, masks, SelectZero
    n = 4099
    c["t2_mask_4099"] = ([n, n], [column(n, 3), column(n, 9)], program([n, n], [
        "node $a = ArenaInput f64x8 a=0",
        "node $b = ArenaInput f64x8 a=1",
        "node $z = ConstF64 f64x1 const=0.0",
        "node $t = ConstF64 f64x1 const=0.25",
        "node $g = CmpGt maskx8 a=$a b=$z",
        "node $l = CmpLt maskx8 a=$b b=$t",
        "node $e = CmpEq maskx8 a=$a b=$b",
        "node $m1 = MaskAnd maskx8 a=$g b=$l",
        "node $m2 = MaskOr maskx8 a=$m1 b=$e",
        "node $p = Mul f64x8 a=$a b=$b",
        "node $sel = SelectZero f64x8 a=$m2 b=$p",
        "node $sc = SelectZero f64x8 a=$l b=$t",
        "node $both = Add f64x8 a=$sel b=$sc",
        "node $s = ReduceSum f64x1 a=$both",
        "output $s"]))
    n = 8191
    c["t2_sel_8191"] = ([n], [column(n, 3)], program([n], [
        "node $x = ArenaInput f64x8 a=0",
        "node $z = ConstF64 f64x1 const=0.0",
        "node $m = CmpLt maskx8 a=$x b=$z",
        "node $sel = SelectZero f64x8 a=$m b=$x",
        "node $s = ReduceSum f64x1 a=$sel",
        "output $s"]))
    # item 4: L1 tile plan (several reductions, post-reduce scalars, a dead node)
    n = 2053
    c["t2_plan_2053"] = ([n, n], [column(n, 41), column(n, 43)], program([n, n], [
        "node $a = ArenaInput f64x8 a=0",
        "node $b = ArenaInput f64x8 a=1",
        "node $z = ConstF64 f64x1 const=0.0",
        "node $m = CmpGt maskx8 a=$a b=$z",
        "node $sa = SelectZero f64x8 a=$m b=$a",
        "node $r1 = ReduceSum f64x1 a=$sa",
        "node $r2 = ReduceSum f64x1 a=$b",
        "node $dead = Ln f64x8 a=$a",
        "node $p = Sub f64x1 a=$r1 b=$r2",
        "node $k = ConstF64 f64x1 const=2.0",
        "node $o = Mul f64x1 a=$p b=$k",
        "output $o"]))
    n = 4099
    c["t2_plan_max_4099"] = ([n, n], [column(n, 47), column(n, 53)], program([n, n], [
        "node $a = ArenaInput f64x8 a=0",
        "node $b = ArenaInput f64x8 a=1",
        "node $r1 = ReduceSum f64x1 a=$a",
        "node $r2 = ReduceSum f64x1 a=$b",
        "node $mx = Max f64x1 a=$r1 b=$r2",
        "node $o = Min f64x1 a=$mx b=$r1",
        "output $o"]))
    # item 3: ArenaZoneMap tile skipping (clustered data: whole tiles are provably all-false)
    n = 8191
    c["t2_zone_8191"] = ([n], [clustered(n, 61, {1, 4, 7})], program([n], [
        "node $x = ArenaInput f64x8 a=0",
        "node $t = ConstF64 f64x1 const=100.0",
        "node $m = CmpGt maskx8 a=$x b=$t",
        "node $sq = Mul f64x8 a=$x b=$x",
        "node $sel = SelectZero f64x8 a=$m b=$sq",
        "node $s = ReduceSum f64x1 a=$sel",
        "output $s"]))
    n = 8191
    c["t2_zone_and_8191"] = ([n, n], [clustered(n, 67, {0, 1, 4, 5}), clustered(n, 71, {0, 3, 4, 7})], program([n, n], [
        "node $a = ArenaInput f64x8 a=0",
        "node $b = ArenaInput f64x8 a=1",
        "node $t = ConstF64 f64x1 const=100.0",
        "node $u = ConstF64 f64x1 const=-100.0",
        "node $m1 = CmpGt maskx8 a=$a b=$t",
        "node $m2 = CmpLt maskx8 a=$b b=$u",
        "node $m = MaskAnd maskx8 a=$m1 b=$m2",
        "node $p = Add f64x8 a=$a b=$b",
        "node $sel = SelectZero f64x8 a=$m b=$p",
        "node $s = ReduceSum f64x1 a=$sel",
        "output $s"]))
    n = 8191
    c["t2_zone_or_8191"] = ([n, n], [clustered(n, 73, {0, 1, 2, 3, 4, 5, 6, 7}), clustered(n, 79, {1, 3, 5, 7})], program([n, n], [
        "node $a = ArenaInput f64x8 a=0",
        "node $b = ArenaInput f64x8 a=1",
        "node $t = ConstF64 f64x1 const=100.0",
        "node $u = ConstF64 f64x1 const=-100.0",
        "node $m1 = CmpGt maskx8 a=$a b=$t",
        "node $m2 = CmpLt maskx8 a=$b b=$u",
        "node $m = MaskOr maskx8 a=$m1 b=$m2",
        "node $sel = SelectZero f64x8 a=$m b=$b",
        "node $s = ReduceSum f64x1 a=$sel",
        "output $s"]))
    # the whole-column lane shape (Rust ExactPredicatedKernel, used without a zone map)
    n = 2053
    c["t2_fast_id_2053"] = ([n], [column(n, 83)], program([n], [
        "node $x = ArenaInput f64x8 a=0",
        "node $t = ConstF64 f64x1 const=-0.5",
        "node $m = CmpGt maskx8 a=$x b=$t",
        "node $sel = SelectZero f64x8 a=$m b=$x",
        "node $s = ReduceSum f64x1 a=$sel",
        "output $s"]))
    n = 1025
    c["t2_fast_mulc_1025"] = ([n], [column(n, 89)], program([n], [
        "node $x = ArenaInput f64x8 a=0",
        "node $k = ConstF64 f64x1 const=3.0",
        "node $t = ConstF64 f64x1 const=0.0",
        "node $m = CmpGt maskx8 a=$x b=$t",
        "node $v = Mul f64x8 a=$k b=$x",
        "node $sel = SelectZero f64x8 a=$m b=$v",
        "node $s = ReduceSum f64x1 a=$sel",
        "output $s"]))
    n = 4099
    c["t2_fast_div_4099"] = ([n], [column(n, 97)], program([n], [
        "node $x = ArenaInput f64x8 a=0",
        "node $k = ConstF64 f64x1 const=7.0",
        "node $t = ConstF64 f64x1 const=0.0",
        "node $m = CmpGt maskx8 a=$x b=$t",
        "node $v = Div f64x8 a=$x b=$k",
        "node $sel = SelectZero f64x8 a=$m b=$v",
        "node $s = ReduceSum f64x1 a=$sel",
        "output $s"]))
    n = 1024
    c["t2_fast_add_1024"] = ([n], [column(n, 101)], program([n], [
        "node $x = ArenaInput f64x8 a=0",
        "node $k = ConstF64 f64x1 const=-2.5",
        "node $t = ConstF64 f64x1 const=0.0",
        "node $m = CmpGt maskx8 a=$x b=$t",
        "node $v = Add f64x8 a=$x b=$k",
        "node $sel = SelectZero f64x8 a=$m b=$v",
        "node $s = ReduceSum f64x1 a=$sel",
        "output $s"]))
    n = 7
    c["t2_tiny_7"] = ([n], [column(n, 103)], program([n], [
        "node $x = ArenaInput f64x8 a=0",
        "node $t = ConstF64 f64x1 const=0.0",
        "node $m = CmpLt maskx8 a=$x b=$t",
        "node $sel = SelectZero f64x8 a=$m b=$x",
        "node $s = ReduceSum f64x1 a=$sel",
        "output $s"]))
    # not the fast shape (two columns in v): the tile order, with the zone map skip
    n = 8191
    c["t2_zone_gen_8191"] = ([n, n], [clustered(n, 107, {1, 4, 7}), column(n, 109)], program([n, n], [
        "node $a = ArenaInput f64x8 a=0",
        "node $b = ArenaInput f64x8 a=1",
        "node $t = ConstF64 f64x1 const=100.0",
        "node $m = CmpGt maskx8 a=$a b=$t",
        "node $p = Mul f64x8 a=$a b=$b",
        "node $sel = SelectZero f64x8 a=$m b=$p",
        "node $s = ReduceSum f64x1 a=$sel",
        "output $s"]))
    # ReduceMax and ReduceMin: the accumulator is folded element by element in tile order (Rust
    # acc.max(x), acc.min(x)), not with the 8-lane tree of ReduceSum
    n = 2053
    c["t2_rminmax_2053"] = ([n, n], [column(n, 151), column(n, 157)], program([n, n], [
        "node $a = ArenaInput f64x8 a=0",
        "node $b = ArenaInput f64x8 a=1",
        "node $p = Mul f64x8 a=$a b=$b",
        "node $rmax = ReduceMax f64x1 a=$p",
        "node $rmin = ReduceMin f64x1 a=$a",
        "node $o = Sub f64x1 a=$rmax b=$rmin",
        "output $o"]))
    n = 8191
    c["t2_rminmax_zone_8191"] = ([n, n], [clustered(n, 163, {1, 4, 7}), clustered(n, 167, {0, 2, 5})], program([n, n], [
        "node $a = ArenaInput f64x8 a=0",
        "node $b = ArenaInput f64x8 a=1",
        "node $t = ConstF64 f64x1 const=100.0",
        "node $u = ConstF64 f64x1 const=-100.0",
        "node $m1 = CmpGt maskx8 a=$a b=$t",
        "node $m2 = CmpLt maskx8 a=$b b=$u",
        "node $s1 = SelectZero f64x8 a=$m1 b=$a",
        "node $s2 = SelectZero f64x8 a=$m2 b=$b",
        "node $rmax = ReduceMax f64x1 a=$s1",
        "node $rmin = ReduceMin f64x1 a=$s2",
        "node $o = Add f64x1 a=$rmax b=$rmin",
        "output $o"]))
    # signed zeros and a NaN in the input: NaN is ignored by max and min; the sign of a zero result
    # depends on the order of the elements (the output is the reduction itself)
    n = 1025
    base = column(n, 173)
    neg = [-(abs(v) + 0.5) for v in base]
    neg[2] = 0.0
    neg[1024] = -0.0
    neg[500] = float("nan")
    pos = [abs(v) + 0.5 for v in base]
    pos[2] = -0.0
    pos[1024] = 0.0
    pos[500] = float("nan")
    c["t2_rmax_zero_1025"] = ([n], [neg], program([n], [
        "node $a = ArenaInput f64x8 a=0",
        "node $r = ReduceMax f64x1 a=$a",
        "output $r"]))
    c["t2_rmin_zero_1025"] = ([n], [pos], program([n], [
        "node $a = ArenaInput f64x8 a=0",
        "node $r = ReduceMin f64x1 a=$a",
        "output $r"]))
    # Sqrt: correctly rounded (IEEE). The column holds zeros, subnormals, the smallest normal, large
    # values and negative values (Abs makes them positive); the post case takes Sqrt of two reductions.
    n = 1025
    sq = [abs(v) for v in column(n, 179)]
    for i, v in [(0, 0.0), (1, 5e-324), (2, 2.5e-310), (3, 2.2250738585072014e-308), (4, 1e300),
                 (5, -7.0), (6, 2.0), (500, 1e-320), (1024, -0.0), (700, 1.7976931348623157e308)]:
        sq[i] = v
    c["t2_sqrt_1025"] = ([n], [sq], program([n], [
        "node $x = ArenaInput f64x8 a=0",
        "node $ab = Abs f64x8 a=$x",
        "node $sq = Sqrt f64x8 a=$ab",
        "node $r = ReduceSum f64x1 a=$sq",
        "output $r"]))
    n = 2053
    c["t2_sqrt_post_2053"] = ([n, n], [column(n, 181), column(n, 191)], program([n, n], [
        "node $x = ArenaInput f64x8 a=0",
        "node $y = ArenaInput f64x8 a=1",
        "node $xx = Mul f64x8 a=$x b=$x",
        "node $r1 = ReduceSum f64x1 a=$xx",
        "node $ay = Abs f64x8 a=$y",
        "node $r2 = ReduceMax f64x1 a=$ay",
        "node $s1 = Sqrt f64x1 a=$r1",
        "node $s2 = Sqrt f64x1 a=$r2",
        "node $o = Add f64x1 a=$s1 b=$s2",
        "output $o"]))
    # ArenaMutate: the value is the column node b; arena 1 is a mutable arena that is never read.
    # Both consumers of the mutated value are checked (a reduction and a Sub with a column).
    n = 2053
    c["t2_mutate_2053"] = ([n, n], [column(n, 193), column(n, 197)],
        "arena 0 len=%d lane=f64x8\narena 1 len=%d lane=f64x8 mut=true ver=1\n" % (n, n) + "".join(line + "\n" for line in [
        "node $x = ArenaInput f64x8 a=0",
        "node $y = Mul f64x8 a=$x b=$x",
        "node $w = ArenaMutate f64x8 a=1 b=$y",
        "node $s1 = ReduceSum f64x1 a=$w",
        "node $d = Sub f64x8 a=$w b=$x",
        "node $s2 = ReduceMax f64x1 a=$d",
        "node $o = Sub f64x1 a=$s1 b=$s2",
        "output $o"]))
    # AssertContract (identity on a finite value): the whole-column lane shape stays on when the only
    # post-reduce nodes are AssertContract (Rust only_wrapper_epilogue); the post case has a
    # non-wrapper post node (Sub), so the general tile order is used
    n = 2053
    c["t2_assert_fast_2053"] = ([n], [column(n, 83)], program([n], [
        "node $x = ArenaInput f64x8 a=0",
        "node $t = ConstF64 f64x1 const=-0.5",
        "node $m = CmpGt maskx8 a=$x b=$t",
        "node $sel = SelectZero f64x8 a=$m b=$x",
        "node $s = ReduceSum f64x1 a=$sel",
        "node $o = AssertContract f64x1 a=$s b=0",
        "output $o"]))
    n = 2053
    c["t2_assert_post_2053"] = ([n, n], [column(n, 211), column(n, 223)], program([n, n], [
        "node $x = ArenaInput f64x8 a=0",
        "node $y = ArenaInput f64x8 a=1",
        "node $xx = Mul f64x8 a=$x b=$y",
        "node $r1 = ReduceSum f64x1 a=$xx",
        "node $r2 = ReduceMax f64x1 a=$y",
        "node $a1 = AssertContract f64x1 a=$r1 b=0",
        "node $d = Sub f64x1 a=$a1 b=$r2",
        "node $o = AssertContract f64x1 a=$d b=0",
        "output $o"]))
    # ArenaSlice: the window [lo, hi) of the proof is the domain; tiles start at lo (not at a multiple
    # of 1024), so the tile sums are taken over the window only
    n = 2053
    c["t2_slice_1800"] = ([n], [column(n, 227)],
        "arena 0 len=%d lane=f64x8\nproof 1 rule=slice_bounds target=0 lo=100 hi=1900 witness=0\n" % n + "".join(line + "\n" for line in [
        "node $x = ArenaInput f64x8 a=0",
        "node $sl = ArenaSlice f64x8 proof=1 a=$x",
        "node $sq = Mul f64x8 a=$sl b=$sl",
        "node $r = ReduceSum f64x1 a=$sq",
        "output $r"]))
    n = 4099
    c["t2_slice_post_4099"] = ([n, n], [column(n, 229), column(n, 233)],
        "arena 0 len=%d lane=f64x8\narena 1 len=%d lane=f64x8\n" % (n, n) +
        "proof 1 rule=slice_bounds target=0 lo=7 hi=4000 witness=0\n" +
        "proof 2 rule=slice_bounds target=1 lo=7 hi=4000 witness=0\n" + "".join(line + "\n" for line in [
        "node $x = ArenaInput f64x8 a=0",
        "node $y = ArenaInput f64x8 a=1",
        "node $sx = ArenaSlice f64x8 proof=1 a=$x",
        "node $sy = ArenaSlice f64x8 proof=2 a=$y",
        "node $p = Mul f64x8 a=$sx b=$sy",
        "node $r1 = ReduceSum f64x1 a=$p",
        "node $r2 = ReduceMax f64x1 a=$sx",
        "node $d = Sub f64x1 a=$r1 b=$r2",
        "output $d"]))
    # unary math (Abs, Floor, Ceil): on columns, and after the reductions (post-reduce scalars)
    n = 1025
    c["t2_unary_1025"] = ([n, n], [column(n, 131), column(n, 137)], program([n, n], [
        "node $x = ArenaInput f64x8 a=0",
        "node $y = ArenaInput f64x8 a=1",
        "node $k = ConstF64 f64x1 const=0.3",
        "node $ab = Abs f64x8 a=$x",
        "node $fl = Floor f64x8 a=$y",
        "node $xk = Sub f64x8 a=$x b=$k",
        "node $ce = Ceil f64x8 a=$xk",
        "node $s1 = Add f64x8 a=$ab b=$fl",
        "node $s2 = Add f64x8 a=$s1 b=$ce",
        "node $r = ReduceSum f64x1 a=$s2",
        "output $r"]))
    n = 2053
    c["t2_unary_post_2053"] = ([n, n], [column(n, 139), column(n, 149)], program([n, n], [
        "node $x = ArenaInput f64x8 a=0",
        "node $y = ArenaInput f64x8 a=1",
        "node $k = ConstF64 f64x1 const=7.5",
        "node $r1 = ReduceSum f64x1 a=$x",
        "node $cy = Ceil f64x8 a=$y",
        "node $r2 = ReduceSum f64x1 a=$cy",
        "node $m = Mul f64x1 a=$r1 b=$k",
        "node $fm = Floor f64x1 a=$m",
        "node $ar = Abs f64x1 a=$r2",
        "node $o = Add f64x1 a=$fm b=$ar",
        "output $o"]))
    # two reductions: a tile is skipped only when both guards are all-false on it
    n = 8191
    c["t2_zone_two_8191"] = ([n, n], [clustered(n, 113, {0, 1, 2, 3}), clustered(n, 127, {0, 1, 4, 5})], program([n, n], [
        "node $a = ArenaInput f64x8 a=0",
        "node $b = ArenaInput f64x8 a=1",
        "node $t = ConstF64 f64x1 const=100.0",
        "node $u = ConstF64 f64x1 const=-100.0",
        "node $m1 = CmpGt maskx8 a=$a b=$t",
        "node $m2 = CmpLt maskx8 a=$b b=$u",
        "node $s1 = SelectZero f64x8 a=$m1 b=$a",
        "node $s2 = SelectZero f64x8 a=$m2 b=$b",
        "node $r1 = ReduceSum f64x1 a=$s1",
        "node $r2 = ReduceSum f64x1 a=$s2",
        "node $o = Add f64x1 a=$r1 b=$r2",
        "output $o"]))
    # --- node kinds of stage 5 (Ln, Exp, Fma, Gather, FilterCompact); see README "Stage 5" ---
    # Ln and Exp (tolerance rows in tolerance.txt): both sums are of positive terms, so the output is
    # not near zero and a relative tolerance on the output is meaningful.
    n = 1025
    c["t2_lnexp_1025"] = ([n, n], [column(n, 301), column(n, 307)], program([n, n], [
        "node $a = ArenaInput f64x8 a=0",
        "node $b = ArenaInput f64x8 a=1",
        "node $two = ConstF64 f64x1 const=2.0",
        "node $sc = ConstF64 f64x1 const=0.001",
        "node $aa = Abs f64x8 a=$a",
        "node $p = Add f64x8 a=$aa b=$two",
        "node $lp = Ln f64x8 a=$p",
        "node $bs = Mul f64x8 a=$b b=$sc",
        "node $ep = Exp f64x8 a=$bs",
        "node $s1 = ReduceSum f64x1 a=$lp",
        "node $s2 = ReduceSum f64x1 a=$ep",
        "node $o = Add f64x1 a=$s1 b=$s2",
        "node $lo = Ln f64x1 a=$o",
        "output $lo"]))
    # Ln and Exp of the reduction results (post-reduce scalars), on a 2053-element column with a
    # constant argument (Ln(1.0) = 0 exactly, Exp(0.0) = 1 exactly)
    n = 2053
    c["t2_lnexp_post_2053"] = ([n], [column(n, 311)], program([n], [
        "node $a = ArenaInput f64x8 a=0",
        "node $one = ConstF64 f64x1 const=1.0",
        "node $z = ConstF64 f64x1 const=0.0",
        "node $l1 = Ln f64x1 a=$one",
        "node $e0 = Exp f64x1 a=$z",
        "node $aa = Abs f64x8 a=$a",
        "node $q = Add f64x8 a=$aa b=$one",
        "node $lq = Ln f64x8 a=$q",
        "node $r = ReduceSum f64x1 a=$lq",
        "node $sc = ConstF64 f64x1 const=0.001",
        "node $rs = Mul f64x1 a=$r b=$sc",
        "node $er = Exp f64x1 a=$rs",
        "node $m = Mul f64x1 a=$er b=$e0",
        "node $o = Add f64x1 a=$m b=$l1",
        "output $o"]))
    # Fma: c = -round(a*b), so a*b + c is the exact rounding residual (a single rounding matters);
    # the second Fma has a constant addend.
    n = 1025
    fa = column(n, 401)
    fb = column(n, 409)
    fc = [-(x * y) for x, y in zip(fa, fb)]
    c["t2_fma_1025"] = ([n, n, n], [fa, fb, fc], program([n, n, n], [
        "node $a = ArenaInput f64x8 a=0",
        "node $b = ArenaInput f64x8 a=1",
        "node $c = ArenaInput f64x8 a=2",
        "node $k = ConstF64 f64x1 const=0.1",
        "node $f1 = Fma f64x8 a=$a b=$b c=$c",
        "node $f2 = Fma f64x8 a=$a b=$c c=$k",
        "node $s1 = ReduceSum f64x1 a=$f1",
        "node $s2 = ReduceSum f64x1 a=$f2",
        "node $o = Add f64x1 a=$s1 b=$s2",
        "output $o"]))
    # Fma on special values: signed zeros, subnormal products and addends, a product that overflows
    # to +inf (the sum is +inf, not NaN), exact cancellation (sum +0.0), and large magnitudes.
    n = 2053
    sa = column(n, 419)
    sb = column(n, 421)
    sc3 = column(n, 431)
    for i, (x, y, z) in enumerate([
            (0.0, -5.0, -0.0), (-0.0, -3.0, 0.0), (-0.0, -2.0, -0.0), (2.0 ** -600, 2.0 ** -500, 3 * 2.0 ** -1074),
            (2.0 ** -1000, 2.0 ** -40, 2.0 ** -1060), (1.5 ** 400, 1.5 ** 400, -1.0),
            (3.0, 7.0, -21.0), (1e150, 1e150, 0.5), (1.0 + 2.0 ** -52, 1.0 - 2.0 ** -53, -1.0),
            (3.0 * 2.0 ** -1074, 0.5, 2.0 ** -1075), (2.0 ** 1023, 1.0, -(2.0 ** 1023)),
            (-(2.0 ** -1070), 3.0, 2.0 ** -1070)]):
        sa[i], sb[i], sc3[i] = x, y, z
    c["t2_fma_special_2053"] = ([n, n, n], [sa, sb, sc3], program([n, n, n], [
        "node $a = ArenaInput f64x8 a=0",
        "node $b = ArenaInput f64x8 a=1",
        "node $c = ArenaInput f64x8 a=2",
        "node $f = Fma f64x8 a=$a b=$b c=$c",
        "node $s = ReduceSum f64x1 a=$f",
        "output $s"]))
    # Fma as a post-reduce scalar: Fma(r1, r2, k) on two reductions (a*b + c with one rounding)
    n = 2053
    c["t2_fma_post_2053"] = ([n, n], [column(n, 433), column(n, 439)], program([n, n], [
        "node $a = ArenaInput f64x8 a=0",
        "node $b = ArenaInput f64x8 a=1",
        "node $k = ConstF64 f64x1 const=-0.75",
        "node $r1 = ReduceSum f64x1 a=$a",
        "node $r2 = ReduceSum f64x1 a=$b",
        "node $f = Fma f64x1 a=$r1 b=$r2 c=$k",
        "node $g = Fma f64x1 a=$f b=$k c=$r1",
        "output $g"]))
    # Gather: an index column of integers in [0, 2053) into arena 0; then the same through an
    # ArenaSlice window [100, 1900) of arena 0 (the gather bound is the window length, 1800)
    n = 2053
    m = 1025
    c["t2_gather_1025"] = ([n, m], [column(n, 443), index_column(m, 449, n)],
        "arena 0 len=%d lane=f64x8\narena 1 len=%d lane=f64x8\n" % (n, m) +
        "proof 1 rule=gather_bounds target=0 lo=0 hi=%d witness=1\n" % n + "".join(line + "\n" for line in [
        "node $t = ArenaInput f64x8 a=0",
        "node $i = ArenaInput f64x8 a=1",
        "node $g = Gather f64x8 proof=1 a=$t b=$i",
        "node $s = ReduceSum f64x1 a=$g",
        "output $s"]))
    n = 2053
    m = 1025
    c["t2_gather_slice_1025"] = ([n, m], [column(n, 457), index_column(m, 461, 1800)],
        "arena 0 len=%d lane=f64x8\narena 1 len=%d lane=f64x8\n" % (n, m) +
        "proof 1 rule=slice_bounds target=0 lo=100 hi=1900 witness=0\n" +
        "proof 2 rule=gather_bounds target=0 lo=0 hi=1800 witness=1\n" + "".join(line + "\n" for line in [
        "node $x = ArenaInput f64x8 a=0",
        "node $i = ArenaInput f64x8 a=1",
        "node $sl = ArenaSlice f64x8 proof=1 a=$x",
        "node $g = Gather f64x8 proof=2 a=$sl b=$i",
        "node $ab = Abs f64x8 a=$g",
        "node $s = ReduceSum f64x1 a=$ab",
        "output $s"]))
    # FilterCompact: the sum of squares above a threshold, and the min of the kept squares minus the
    # sum (a post-reduce Sub); the kept count is data-dependent (the mask is a column compare)
    n = 2053
    c["t2_filter_2053"] = ([n], [column(n, 463)], program([n], [
        "node $x = ArenaInput f64x8 a=0",
        "node $k = ConstF64 f64x1 const=0.25",
        "node $m = CmpGt maskx8 a=$x b=$k",
        "node $sq = Mul f64x8 a=$x b=$x",
        "node $c = FilterCompact f64x8 a=$m b=$sq",
        "node $s = ReduceSum f64x1 a=$c",
        "node $o = Add f64x1 a=$s b=$k",
        "output $o"]))
    # FilterCompact of a mask from two columns (MaskAnd) of a Fma; Abs, Add and Ln then run on the
    # compacted column (its own length), and the result is added element by element to it
    n = 4099
    c["t2_filter_mixed_4099"] = ([n, n], [column(n, 467), column(n, 479)], program([n, n], [
        "node $x = ArenaInput f64x8 a=0",
        "node $y = ArenaInput f64x8 a=1",
        "node $t = ConstF64 f64x1 const=-0.5",
        "node $m1 = CmpLt maskx8 a=$x b=$y",
        "node $m2 = CmpGt maskx8 a=$y b=$t",
        "node $mm = MaskAnd maskx8 a=$m1 b=$m2",
        "node $fx = Fma f64x8 a=$x b=$y c=$x",
        "node $fc = FilterCompact f64x8 a=$mm b=$fx",
        "node $ac = Abs f64x8 a=$fc",
        "node $two = ConstF64 f64x1 const=2.0",
        "node $p = Add f64x8 a=$ac b=$two",
        "node $ln = Ln f64x8 a=$p",
        "node $z = Add f64x8 a=$fc b=$ln",
        "node $s = ReduceSum f64x1 a=$z",
        "output $s"]))
    # FilterCompact with no kept element: the sum is +0.0
    n = 1025
    c["t2_filter_none_1025"] = ([n], [column(n, 487)], program([n], [
        "node $x = ArenaInput f64x8 a=0",
        "node $k = ConstF64 f64x1 const=1000000.0",
        "node $m = CmpGt maskx8 a=$x b=$k",
        "node $c = FilterCompact f64x8 a=$m b=$x",
        "node $s = ReduceSum f64x1 a=$c",
        "output $s"]))
    # Gather from arena 0, then a Mul and a FilterCompact of the gathered values (one reduction)
    n = 2053
    m = 1025
    c["t2_gather_filter_2053"] = ([n, m], [column(n, 491), index_column(m, 499, n)],
        "arena 0 len=%d lane=f64x8\narena 1 len=%d lane=f64x8\n" % (n, m) +
        "proof 1 rule=gather_bounds target=0 lo=0 hi=%d witness=1\n" % n + "".join(line + "\n" for line in [
        "node $x = ArenaInput f64x8 a=0",
        "node $i = ArenaInput f64x8 a=1",
        "node $k = ConstF64 f64x1 const=3.0",
        "node $g = Gather f64x8 proof=1 a=$x b=$i",
        "node $gk = Mul f64x8 a=$g b=$k",
        "node $m = CmpLt maskx8 a=$g b=$k",
        "node $fc = FilterCompact f64x8 a=$m b=$gk",
        "node $s = ReduceSum f64x1 a=$fc",
        "node $o = Mul f64x1 a=$s b=$k",
        "output $o"]))
    return c


def index_column(n, seed, bound):
    # integer-valued f64 indices in [0, bound) (a 64-bit LCG, as column())
    g = Lcg(seed)
    return [float(int(g.next_u() * bound)) for _ in range(n)]


def stage1():
    for n, seed in [(1025, 11), (2053, 7), (4099, 5), (8191, 3)]:
        yield f"t2_sum_{n}", [n], [column(n, seed)], (
            f"arena 0 len={n} lane=f64x8\nnode $a = ArenaInput f64x8 a=0\n"
            f"node $s = ReduceSum f64x1 a=$a\noutput $s\n")


def write_bin(path, cols):
    with open(path, "wb") as f:
        for col in cols:
            for v in col:
                f.write(struct.pack("<d", v))


def write_case(name, lens, cols, src):
    write_bin(os.path.join(HERE, "arena", f"{name}.bin"), cols)
    with open(os.path.join(HERE, "programs", f"{name}.rul"), "w") as f:
        f.write(src)


def main():
    os.makedirs(os.path.join(HERE, "arena"), exist_ok=True)
    os.makedirs(os.path.join(HERE, "programs"), exist_ok=True)
    for name, lens, cols, src in stage1():
        write_case(name, lens, cols, src)
    for name, spec in cases().items():
        if spec is None:
            continue
        lens, cols, src = spec
        write_case(name, lens, cols, src)


if __name__ == "__main__":
    main()
