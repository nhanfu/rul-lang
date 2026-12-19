# Tier 2 columnar executor (Rul)

`tier2.rul` is the Tier 2 path of the Rust engine (`execute_tier2_fused` in `src/engine.rs`, sequential)
written in Rul. It is a separate program: `selfhost/tier0/tier0.rul` is not changed and has no
columnar opcodes.

Usage: `tier2 <arena data file> < image.rl`. The image is the `.rl` of a columnar program (no
functions); the data file holds its arenas back to back, f64 little-endian, in arena id order. Output:
the f64 result bits as 16 hex digits and a newline (the `.bits` goldens).

Flags (at most two): `--tier0` (the Tier 0 route of `rul run --tier0`), `--interm` (a second line: the
intermediate bytes), `--trace` (the per-node trace of `rul trace`), and for `rul run --mcp-diff` (the
MCP tool rul_test_differential): `--every` runs the whole-column route over every node, dead ones too,
and stops at the first contract failure, as the Rust Tier 0 interpreter (`eval_node_tier0` over all
nodes) does; `--tier1` runs the whole-column route over the live nodes (the Rust Tier 1 stencil), even
for a program the tile plan takes.

## Stages

| Stage | What | Status |
|-------|------|--------|
| 1 | `ArenaInput`, `ReduceSum` (output node) | done |
| 2 | elementwise `Add`, `Sub`, `Mul`, `Div`, `Min`, `Max`; compares `CmpGt`, `CmpLt`, `CmpEq`; `MaskAnd`, `MaskOr`; `SelectZero`; `ConstF64` | done |
| 3 | L1 tile plan: liveness (dead nodes are not run), phases, several reductions, post-reduce scalar nodes | done |
| 4 | tile fusion: every column node is evaluated per 1024-element tile into tile registers (region 5) before the next tile; ArenaZoneMap tile skip (zone maps built from the data, region 8) | done |
| 5 | `Ln`, `Exp`, `Fma` in the tile loop (Ln and Exp are Rul's own routines, see `golden/tier2/tolerance.txt`) | done |
| 6 | whole-column route (Tier 1 of the oracle, `t2::whole`): `FilterCompact`, `Gather`, for a program the tile plan does not take | done |

Not covered (exit 2 when live, `ERR unsupported opcode <op> at node <index>`): multi-core (D-T3). `ArenaSlice` (the window of its proof is the domain:
tiles start at `lo`, the zone skip is off) is done. `ArenaMutate` takes a column value only: the oracle fails on a constant value
(`invalid operand state`, no bits), so the executor exits 2 there. `AssertContract` is the identity
on a finite value; a non-finite one is a runtime error (`ERR contract assertion failed`, exit 1, the
oracle's `rul run` error status; the oracle prints no bits, so there is no golden for it). Ln and Exp are the README stage 3 items of
the older plan; they are not in this track.

## Plan (`t2::plan`)

- Liveness backward from the output. A dead node is never run, so an unsupported dead node is not an
  error (as in Rust).
- Phases per live node, as flags in the node table (region 6): const 1, column 2, reduction 4,
  post-reduce scalar 8. Mask nodes (compares, `MaskAnd`, `MaskOr`) are typed; an arithmetic node
  cannot read a mask, and `SelectZero` needs a mask and a value.
- The output is a reduction or a post-reduce scalar; at least one reduction; every column arena has
  the same length.

## Tile order and the two shapes

Default: the arena is cut into tiles of 1024 elements; inside a tile, element `i` goes to lane `i mod 8`
(in order, from +0.0); the tile sum is `(((l0+l1)+(l2+l3))+(l4+l5))+(l6+l7)`; tile sums are added in
tile order from +0.0. This differs from Tier 0 (one pass) for more than 1024 elements, so the goldens
come from the oracle with `--tier2-bits`, never from Tier 0.

Whole-column shape (the oracle without a zone map, `ExactPredicatedKernel`): one `ReduceSum` of
`SelectZero(CmpGt(column, constant), v)` with `v` = the column, column*column, column*c, c*column,
column/c or column+c, and no post-reduce node. The lanes are kept over the whole column and the tree
is applied once at the end. `t2::fastok` detects it. For `t2_fast_id_2053`, `t2_fast_div_4099` and
`t2_zone_8191` the two shapes differ by one ulp (checked: switching the shape off breaks these three
goldens; the other fast cases give the same bits either way).

## Zone maps (item 3)

Region 8 holds the min and max of each 1024-element tile of each column arena (non-NaN values; an
all-NaN tile is `(+inf, -inf)`). A tile is skipped when every reduction reads `SelectZero(m, _)` and
`m` is provably all-false on the tile by the Rust `TilePrunePlan` rules (`CmpGt`, `CmpLt`, `CmpEq` of
an arena or a constant, `MaskAnd`, `MaskOr`). A skipped tile adds +0.0 to each accumulator. The zone
maps are built by the executor from the data (a pre-pass over the columns); no zone-map file is read.
The oracle (`rul run`) does not use zone maps. `check_tier2.sh` runs tier2.rul with the skip and with the
skip switched off (a copy that differs by one line) and requires the same bits for every program. The
skip is live: with every tile skipped, `t2_zone_8191` gives 0. The skipped tile count can be checked
with a temporary instrumented copy: `t2_zone_8191` skips 3 tiles, `t2_zone_and_8191` 6,
`t2_zone_or_8191` 4, `t2_zone_two_8191` 2, `t2_zone_gen_8191` 3.

The Rust FFI zone-map path (`rul_embed_exec_tier2_1col`) is not the oracle path, but on the whole-column
lane shape it now gives the plain path's bits: the zone branch of `run_fast_predicated_range`
(`src/engine.rs`) keeps the 8 lanes over the whole range, as the plain path does. It was 1 ulp off on
`t2_fast_id_2053`, `t2_fast_div_4099` and `t2_zone_8191` (it summed per tile). The Rust test
`v13_tier2_zonemap_plain_parity_tests` checks that. Rul matches the oracle (`.bits`).

## Checks

```sh
selfhost/bootstrap.sh          # builds selfhost/build/rulc
selfhost/tier2/check_tier2.sh  # goldens in selfhost/golden/tier2
```

`check_tier2.sh` assembles each golden program with the bootstrap assembler and does not run the
verifier on the images (it has no arena support). `rulc` verifies `tier2.rul` itself.
`renumber.py` fixes the function ids after an edit.

## Whole-column route: FilterCompact and Gather

The oracle takes its Tier 1 route (`execute_tier1_verified`) when `build_l1_tile_plan` returns None: a
live `FilterCompact` or `Gather`, or another shape the tile loop does not take. `t2::main` then calls
`t2::whole` (planner result 2), which evaluates every live node over its whole column in node order:

- a column node has its own length (node table field 6); an `ArenaInput` is its arena, an `ArenaSlice`
  its window, `FilterCompact` the number of true mask lanes, `Gather` the length of its index column;
  -1 is a scalar (reduction and post-reduce values), -2 a `ConstF64` (broadcast). Elementwise nodes
  need equal column lengths (`t2::wmerge`); other shapes are exit 2;
- `ReduceSum` is the 8-lane stencil over the whole column (`t2::tilesum` over its length: lane k & 7,
  then the tree), `ReduceMax` and `ReduceMin` fold in order;
- `Gather` reads `target[idx]`; an index that is not an integer in `[0, bound)` of its proof (and below
  the target length) is the oracle's GatherIndexOutOfBounds error: no bits, exit 1;
- the register file (region 5) has stride 2^sh, sh >= 10 and 2^sh at least the longest arena, so the
  elementwise code (`t2::elemany`) is the same as in the tile loop;
- `t2::wbytes` counts the oracle's `intermediate_bytes_allocated` as its `eval_node_tier0` does: 8 per
  lane of a new f64 column (arithmetic, Fma, unary, SelectZero, FilterCompact, Gather, an ArenaSlice
  of a column that is not the input arena itself), 1 per lane of a new mask (compares, MaskAnd,
  MaskOr). `--interm` prints it as a second stdout line; `rul run` shows it as `interm_alloc`.

The goldens for these programs are the oracle's (`golden/tier2/programs/t2_filter_*`, `t2_gather_*`).
The tile-plan goldens are not affected: a program with no FilterCompact or Gather takes the tile loop,
as before.
