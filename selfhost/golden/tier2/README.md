# Tier 2 goldens (sequential path)

Stored results of the Rust Tier 2 path, bit-exact, for the Tier 2 items: the stage 2 elementwise and mask
ops, the L1 tile plan (several reductions, post-reduce scalars), the 1024-element tile fusion, and the
ArenaZoneMap tile skip. Sequential path only (D-T2). Multicore is not covered here (D-T3).

## Oracle

- Binary: `rul` built from this tree with `--tier2-bits` (commit `b71a726` or later), with
  `CARGO_TARGET_DIR=<job tmp>/oracle-tier2 cargo build --release --bin rul`.
- sha256: `d6bc77afe59852df332bb41ab0231e5332b9aa46533917ea152f2e0ae9398266`
- The flag prints one extra line after the normal `rul run` output:
  `[RUL RUN TIER2 BITS] 0x<16 hex>`, the f64 bits of the Tier 2 result. It changes no other output.
- The older build at `/home/nhanjs/projects/rul-lang/target/release/rul` (sha256 `32ac4802…`) does not
  have the flag (`unknown flag --tier2-bits`), so it cannot make goldens.
- Regenerating the other oracle goldens (`selfhost/golden/*/regen.sh`) with this binary and with
  the previous one gives the same files (only ns timing values in `tools/trace` differ between runs).

## Files

| File | What it is |
|------|-----------|
| `programs/<name>.rul` | Source for the oracle: `arena` declarations and nodes. Written by `make_arena.py`. |
| `arena/<name>.bin` | Arena data file for the Rul executor: the arenas back to back, N little-endian f64 each, in arena id order. Written by `make_arena.py` (fixed LCG). |
| `<name>.bits` | Tier 2 result bits, from the oracle (`make_bits.py`). |
| `<name>.exit` | Exit code of that run (0). |
| `<name>.tier0.bits` | Tier 0 result bits, from `rul run --tier0` (for comparison; not a golden for Tier 2). |
| `<name>.zonemap.bits` | Bits of the Rust FFI zone-map path (`rul_embed_exec_tier2_1col`), only for the programs where it differs from `<name>.bits`. See "Zone-map goldens" below. |
| `make_arena.py` | Writes all inputs (`programs/`, `arena/`). Never writes a `.bits` file. |
| `make_bits.py` | Writes `.bits`, `.exit`, `.tier0.bits` from the oracle: `python3 -I make_bits.py <oracle> [name ...]`. It splits `arena/<name>.bin` into `data/arena_<k>.bin` (as `rul run` loads them) in a temporary directory. |

## Cases

Each case is a name, the arena lengths, and what it checks. All are checked by `check_tier2.sh`.

| Name | Arenas | Checks |
|------|--------|--------|
| `t2_sum_1025`, `_2053`, `_4099`, `_8191` | 1 | ReduceSum of one column (stage 1). |
| `t2_ew_1000` | 2 (1000) | Mul, ReduceSum, a single partial tile. |
| `t2_ew_1025` | 2 (1025) | Mul, Add, Sub, Div with a ConstF64. |
| `t2_ew_2053` | 2 (2053) | Min, Max, Sub, Div, Add. |
| `t2_mask_4099` | 2 (4099) | CmpGt, CmpLt, CmpEq, MaskAnd, MaskOr, SelectZero (column and constant value). |
| `t2_sel_8191` | 1 | CmpLt, SelectZero of the column. |
| `t2_tiny_7` | 1 (7) | A column shorter than one lane group. |
| `t2_plan_2053` | 2 (2053) | Two reductions and a post-reduce Sub and Mul; a dead `Ln` node (not run). |
| `t2_plan_max_4099` | 2 (4099) | Post-reduce Max and Min of two reductions. |
| `t2_fast_id_2053` | 1 | Whole-column lane shape, v = column. |
| `t2_fast_mulc_1025` | 1 (1025) | Whole-column lane shape, v = c*column. |
| `t2_fast_div_4099` | 1 (4099) | Whole-column lane shape, v = column/c. |
| `t2_fast_add_1024` | 1 (1024) | Whole-column lane shape, v = column+c, exactly one tile. |
| `t2_zone_8191` | 1 | Zone skip (3 tiles) with the whole-column lane shape. |
| `t2_zone_gen_8191` | 2 | Zone skip (3 tiles), not the lane shape (v = a*b). |
| `t2_zone_and_8191` | 2 | Zone skip (6 tiles) through MaskAnd of two guards. |
| `t2_zone_or_8191` | 2 | Zone skip (4 tiles) through MaskOr (both guards must be false). |
| `t2_zone_two_8191` | 2 | Two reductions: a tile is skipped only when both guards are false (2 tiles). |
| `t2_unary_1025` | 2 (1025) | Abs, Floor, Ceil on columns (mixed signs), Sub, Add, ReduceSum. |
| `t2_unary_post_2053` | 2 (2053) | Floor, Abs, Ceil on columns, and Abs, Floor after the reductions (post-reduce scalars). |
| `t2_rminmax_2053` | 2 (2053) | ReduceMax of a product column and ReduceMin of a column, Sub after both (fold in tile order). |
| `t2_rminmax_zone_8191` | 2 (8191) | ReduceMax and ReduceMin of SelectZero guards (clustered tiles): the tile skip with max(acc, 0) and min(acc, 0). |
| `t2_rmax_zero_1025` | 1 (1025) | ReduceMax with a NaN, +0.0 in tile 0 and -0.0 in tile 1: the result is -0.0 (Rust acc.max(x) returns x on a tie of zeros). |
| `t2_rmin_zero_1025` | 1 (1025) | ReduceMin with a NaN, -0.0 in tile 0 and +0.0 in tile 1: the result is +0.0. |
| `t2_sqrt_1025` | 1 (1025) | Sqrt of Abs of a column with zeros, subnormals, the smallest normal, 1e300 and DBL_MAX (sum of the roots). |
| `t2_sqrt_post_2053` | 2 (2053) | Sqrt after a ReduceSum of squares and after a ReduceMax of Abs (post-reduce scalars). |
| `t2_mutate_2053` | 2 (2053) | ArenaMutate of a column (into a mutable arena 1 that is never read), used by a ReduceSum and a Sub. |
| `t2_slice_1800` | 1 (2053) | ArenaSlice with proof window [100, 1900): tiles start at 100 (not a multiple of 1024). |
| `t2_slice_post_4099` | 2 (4099) | Two ArenaSlice nodes with the same window [7, 4000) (two proofs), a product and a ReduceMax, Sub after both. |
| `t2_assert_fast_2053` | 1 (2053) | AssertContract after a SelectZero(CmpGt(column, -0.5), column) sum: the whole-column lane shape stays on (the golden differs from the general tile order). |
| `t2_assert_post_2053` | 2 (2053) | AssertContract on a reduction, a Sub with a ReduceMax, and AssertContract on the Sub (post-reduce chain). |
| `t2_filter_2053` | 1 (2053) | FilterCompact of a square under CmpGt (whole-column route), ReduceSum, Add of a constant after it. |
| `t2_filter_mixed_4099` | 2 (4099) | FilterCompact of a MaskAnd of two compares, Fma, Abs, Ln, Add, ReduceSum (whole-column route). |
| `t2_filter_none_1025` | 1 (1025) | FilterCompact with no true lane: ReduceSum of an empty column (+0.0). |
| `t2_gather_1025` | 2 (2053, 1025) | Gather of a column by an integer index column (the index column is shorter than the target), ReduceSum. |
| `t2_gather_filter_2053` | 2 (2053, 1025) | Gather, Mul, CmpLt, FilterCompact of the gathered values, ReduceSum, Mul after it. |
| `t2_gather_slice_1025` | 2 (2053, 1025) | ArenaSlice window [100, 1900) as the Gather target (proof window, bound 1800), Abs, ReduceSum. |

Multi-arena cases: the arenas are back to back in `arena/<name>.bin`; for the oracle, `make_bits.py` writes
one `data/arena_<k>.bin` per declared arena.

## How to regenerate

```
python3 -I selfhost/golden/tier2/make_arena.py                     # inputs (programs/, arena/)
python3 -I selfhost/golden/tier2/make_bits.py <oracle rul> [name]  # bits, exit, tier0 bits
```

The goldens are not made by `regen.sh`, and the run must use the `data/` input (never the
synthetic demo data that `rul run` uses when `data/` is missing). Never make a `.bits` file from the Rul
executor's output.

## Zone-map goldens (FFI path)

The oracle path (`.bits`) is `rul run`, with no zone map. The Rust FFI entry `rul_embed_exec_tier2_1col`
builds a zone map and runs `execute_tier2_with_zonemap`. On the whole-column lane shape
(`ExactPredicatedKernel`) that path sums each 1024-element tile separately, while the no-zone path keeps
8 lanes over the whole column. So the same program can differ by 1 ulp:

| Name | `.bits` (oracle, no zone map) | `.zonemap.bits` (FFI zone-map path) |
|------|------|------|
| `t2_fast_id_2053` | `4110fe8bff06d2d4` | `4110fe8bff06d2d5` |
| `t2_fast_div_4099` | `40f73a4dbc734678` | `40f73a4dbc734677` |
| `t2_zone_8191` | `41e272d88146ef44` | `41e272d88146ef45` |

Provenance: the `rul` binary has no flag for the FFI path, so these were not made by it. They come from
the Rust library at this tree, from a scratch crate outside the repo that calls `rul_embed_exec_tier2_1col`
on the program (assembled with `rul::transpiler::assemble_rul`) and the arena data of `arena/<name>.bin`.
Each was run three times with the same result. The `.zonemap.bits` are never made from the Rul executor.
`check_tier2.sh` requires each one to differ from `.bits`; it does not require Rul to match them.

## Not covered yet

- Multi-core (D-T3). Ln and Exp are Rul's own routines (tolerance rows), Fma is exact; FilterCompact and
  Gather run on the whole-column route (`selfhost/tier2/README.md`).
