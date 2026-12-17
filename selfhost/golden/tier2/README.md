# Tier 2 goldens (sequential path)

Stored results of the Rust Tier 2 path, bit-exact, for the P8 WP-tier2 items (tile fusion of
1024 elements, ArenaZoneMap tile skipping, L1 tile plan). Sequential path only (D-T2). Multicore
is not covered here (D-T3).

## Oracle

- Binary: `rul` built from this tree with `--tier2-bits` (commit `b71a726`, flag added on top of
  the red test `d121c65`), with
  `CARGO_TARGET_DIR=<job tmp>/oracle-tier2 cargo build --release --bin rul`.
- sha256: `d6bc77afe59852df332bb41ab0231e5332b9aa46533917ea152f2e0ae9398266`
- The flag prints one extra line after the normal `rul run` output:
  `[RUL RUN TIER2 BITS] 0x<16 hex>`, the f64 bits of the Tier 2 result. It changes no other output.
- Regenerating the other oracle goldens (`selfhost/golden/*/regen.sh`) with this binary and with
  the previous one gives the same files (only ns timing values in `tools/trace` differ between runs).

## Files

| File | What it is |
|------|-----------|
| `programs/<name>.rul` | Source: one arena column (`arena 0 len=N lane=f64x8`), `ReduceSum`. |
| `arena/<name>.bin` | Input column, N little-endian f64. Made by `make_arena.py` (fixed LCG). |
| `<name>.bits` | Tier 2 result bits, from `rul run --tier2-bits` (run in a directory with `data/arena_0.bin` = the `.bin` file). |
| `<name>.exit` | Exit code of that run (0). |
| `<name>.tier0.bits` | Tier 0 result bits, from `rul run --tier0` (for comparison; not a golden for Tier 2). |

## Cases

| Name | N | Tier 2 bits | Tier 0 bits | Tier 2 = Tier 0? |
|------|---|-------------|-------------|------------------|
| `t2_sum_1025` | 1025 | `c0a85a046ba65eaa` | `c0a85a046ba65eaa` | yes |
| `t2_sum_2053` | 2053 | `c0eb7536d26c26a1` | `c0eb7536d26c269a` | no (7 ulp) |
| `t2_sum_4099` | 4099 | `c0e3340e2a6ae80b` | `c0e3340e2a6ae810` | no |
| `t2_sum_8191` | 8191 | `c0dd6c0dcfaf580d` | `c0dd6c0dcfaf584a` | no |

Each Tier 2 run was done twice; the bits are the same both times.

## How to regenerate

```
python3 -I selfhost/golden/tier2/make_arena.py          # inputs
# per case, in an empty directory D:
mkdir -p D/data && cp arena/<name>.bin D/data/arena_0.bin && cp programs/<name>.rul D/p.rul
cd D && <oracle> run --tier2-bits p.rul </dev/null       # bits line, exit code
cd D && <oracle> run --tier0 p.rul </dev/null            # Tier 0 bits (bits=0x... on the OK line)
```

The goldens are not made by `regen.sh`, and the run must use the `data/` input (never the
synthetic demo data that `rul run` uses when `data/` is missing).

## Not covered yet

- No Rul implementation of Tier 2 exists: `selfhost/tier0/tier0.rul` has no columnar opcode
  (ArenaInput, ReduceSum, Cmp*, Mask*, Gather, FilterCompact). So nothing here is checked by a
  gate script yet.
- Only `ArenaInput` + `ReduceSum` (sum). No elementwise ops, masks, zone maps or multi-arena
  programs, so items 3 (ArenaZoneMap skipping) and 4 (L1 tile plan) have no golden yet.
