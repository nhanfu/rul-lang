# Tier 2 columnar executor (Rul)

`tier2.rul` is the Tier 2 path of the Rust engine (`execute_tier2_fused` in `src/engine.rs`, sequential)
written in Rul. It is a separate program: `selfhost/tier0/tier0.rul` is not changed and has no
columnar opcodes.

Usage: `tier2 <arena data file> < image.rl`. The image is the `.rl` of a columnar program (no
functions); the data file holds its arenas back to back, f64 little-endian. Output: the f64 result
bits as 16 hex digits and a newline (the `.bits` goldens).

## Stages

| Stage | Opcodes | Status |
|-------|---------|--------|
| 1 | `ArenaInput`, `ReduceSum` (output node) | done: `check_tier2.sh` 4 same, 0 different |
| 2 | elementwise (`Add`, `Sub`, `Mul`, `Div`), compares, masks, `SelectZero`, `ConstF64` | not started |
| 3 | `Ln`, `Exp` | not started |

Anything else exits 2 with `ERR unsupported opcode <op> at node <index>`.

## Tile order (stage 1)

Sequential Tier 2 sums the arena in tiles of 1024 elements. Inside a tile, element `i` goes to lane
`i mod 8` (in order, from +0.0); the tile sum is `((l0+l1)+(l2+l3))+((l4+l5)+(l6+l7))`; tile sums are
added in tile order from +0.0. This differs from Tier 0 (one pass) for more than 1024 elements, so the
goldens come from the oracle with `--tier2-bits`, never from Tier 0.

The f64 arithmetic is the soft-float code of `tier0.rul` (copied, lines for `fbitlen` .. `fcast`).

## Checks

```sh
selfhost/bootstrap.sh          # builds selfhost/build/rulc
selfhost/tier2/check_tier2.sh  # goldens in selfhost/golden/tier2
```

`check_tier2.sh` assembles each golden program with the bootstrap assembler and does not run the
verifier (it has no arena support). `renumber.py` fixes the function ids after an edit.
