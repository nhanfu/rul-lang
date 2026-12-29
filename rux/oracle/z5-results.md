# Z5 results: mutation of rux and rux-zig, and verifier gaps

Produced by `sh rux/check_rux_zig.sh` (full run). The raw list of accepted wrong proofs is written to `rux/build/rux_zig_gaps.txt` (git-ignored); this file records the counts and the gaps.

## A. Source mutants (rux and rux-zig must agree)

Mutations of every tests/rux program: drop, raise, zero or set to 1000001 each `@bound(N)`; move the first region declaration to the end; change an `effects(...)` group; `cap NONE`; `cap auto`; delete a drop/move/new/free/grow line. Each mutant is run with checks and with `--no-check`, and compared on stdout, stderr and exit status.

- mutants: 347, runs: 694, same: 692 (accepted 533, rejected 159), different: 0.
- 2 runs where rux exits 71 with no message on a `--no-check` mutant of err_ffi_form (the extern call with a malformed argument); rux-zig reports the form error. This was a rux defect, counted as `rux_crashes`; it is fixed since (2026-12-28, test `err_ffi_form_nocheck`), so the count is 0 now.
- Divergences found by this step and fixed in rux-zig (each is now also a unit test or a gate case): loop and index bound above 1000000 (position at the number, `--no-check` skips it), `move` error position and detail, break/continue outside a loop and unknown labels under `--no-check` (nothing is emitted), conditional break inside a lease, duplicate and far-apart switch cases under `--no-check`, `let` assignment, no-`entry` and x64 float errors under `--no-check`, the `cap` warning, FFI under an explicit cap (rux does not check it), the order of the index proof label in a store.

## B. Proof-line mutants (the verifier must reject wrong proofs)

Mutations of every `proof N rule=...` line of the lowered programs: hi+1, hi-1, target+1, witness+1, lo+1. 580 mutants: asm rejects 0, vfy rejects 445, vfy ACCEPTS 135.

An accepted mutant is a verifier gap only when the new claim is false or weaker than the real fact in the unsafe direction. Classification of the 135 (by rule and mutation, from build/rux_zig_gaps.txt):

| Rule | Mutation | Count | Reading |
|---|---|---|---|
| loop_bound | hi_down | 16 | GAP: a loop bound smaller than the real iteration count is accepted (example: arith, `hi=30` changed to `hi=29`). vfy does not check the number against the loop. |
| loop_bound | hi_up | 14 | sound: a larger bound is a weaker claim |
| region_decl | hi_up | 67 | GAP when the program indexes by the declared max: a larger declared max accepted; vfy takes the declaration as the truth (the runtime `RegionNew` is the check) |
| region_decl | hi_down | 17 | sound for indexing: a smaller max is a stronger requirement; accepted when no access depends on it |
| region_decl | lo_up | 12 | GAP: a raised `lo` (min length) accepted without a check against `RegionNew` |
| slice_bounds | hi_down, lo_up, witness_up | 1, 1, 3 | GAP: witness changed to another node is accepted; lo/hi not tied to the arena length |
| gather_bounds | hi_down, hi_up, lo_up | 1, 1, 1 | GAP: bounds are not checked against the slice |
| const_data_in_bounds | hi_up | 1 | GAP: a hi above the data length accepted (data_bound) |

Not covered by B: `witness_up` on region_decl and loop_bound (witness is not a number there), `target_up` was rejected by vfy in every case, and `block_sig`, `func_sig`, chan, call_table and br_table lines are not `proof N` lines with numeric fields, so they are not mutated here.

These are findings about vfy, not about rux-zig; they are recorded, not fixed (vfy is outside this task).
