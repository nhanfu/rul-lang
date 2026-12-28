# Porting the Zig oracle to the compiler of today (status)

The oracle (`rux/oracle/zig`, binary `rux-zig`) was written on 2026-12-27 against the compiler of `75f5cd54`
(9406 lines of Rux). The compiler of develop (`88ccab5f`) is about 41000 lines: modules (`use`, `part`, packages),
records as values, tagged unions, generics and traits, sized integers and f32, region parameters, contracts,
SysResult, the Io model (Io, futures, groups, select, evented, cancellation, coroutines), linear values and the
`mut`/`move` marks, refined types and test blocks. On 2026-12-28 the owner chose to port all of it (not a subset),
on the branch `claude/zig-oracle-port`, merged into develop only on the owner's word.

## How the port is done

- The structure stays the oracle's own (an AST, a parser and a lowering in Zig), not the token and node tables of
  the Rux compiler. Where the design documents (`doc/design/highlevel.md`, `rux-types.md`, `rux-io*.md`,
  `rux-proof.md`, `error-handling.md`, ...) do not fix a detail that the output shows (an order of nodes, the text of
  a message, when a check runs), the rule is read from the compiler's source and the place is named in a comment.
  So this port is less independent than plan rule 1 of `doc/design/zig-oracle-plan.md` asked: a rule that the
  compiler gets wrong and the documents do not state can be copied. The differences that the oracle finds are
  still real differences between two implementations of the same output.
- Driver: `rux/check_rux_zig.sh` (Z0 to Z5). It reads the `# case` block of each test and gives both compilers
  the `--lib` options of `rul test`.

## Progress (tests of rux/tests/rux whose lowering is byte-identical, `rux-zig NAME.rux` against `rux`)

| Date | Same | Different | Step |
|---|---|---|---|
| 2026-12-28 | 126 | 627 | start (oracle of 75f5cd54, paths moved to the layout of develop) |
| 2026-12-28 | 163 | 590 | test blocks dropped; sized integers, f32, typed let/var, truncate_T, wrapping_*, i64_sat |
| 2026-12-28 | 176 | 577 | contracts: requires, ensures, invariant, forall, pure fn, `result` |
| 2026-12-28 | 213 | 540 | modules: `use`, qualified names, unit numbering, dead functions, their errors; callee-first order |
| 2026-12-28 | 218 | 535 | `@depth(N)` |
| 2026-12-28 | 285 | 468 | SysResult: switch arms, one take, `res_*` builtins, return of Ok/Err |
| 2026-12-28 | 293 | 460 | noreturn |
| 2026-12-28 | 318 | 435 | `struct`: layout in cells, record lines, regions of structs, fields and array fields |
| 2026-12-28 | 342 | 411 | struct values: literals, moves, parameters and results, heal of moved regions |
| 2026-12-28 | 366 | 387 | region parameters: copies `NAME/k`, their effects, `mut` marks and the warning |
| 2026-12-28 | 374 | 379 | data blocks of modules in segment 0, string form of keys and constants, enums of modules |
| 2026-12-28 | 438 | 315 | the Io model: Io handles, io_async/io_concurrent/io_await, groups, select, evented |
| 2026-12-28 | 458 | 295 | Io cancellation |
| 2026-12-28 | 603 | 150 | generics and traits: the descriptor table, the hidden descriptor parameter, generic structs in the shared region |
| 2026-12-28 | 618 | 135 | coroutines |
| 2026-12-28 | 671 | 82 | leases, try_recv, externs of modules, fixed arrays, linear structs, tagged unions, parts |
| 2026-12-28 | 702 | 51 | bound structs (D-D58 to D-D70), `own` and `moves` syntax, byte arrays of generic structs: the arena runs |
| 2026-12-28 | 745 | 8 | `opaque`, `unique`, holders, and the ownership check of rx::ow_* (`own`, `moves`, worker reach) |
| 2026-12-28 | 750 | 3 | bound struct values as parameters, results and moves; refined types |
| 2026-12-28 | 753 | 0 | struct names qualified by unit (`m2_Point`), generic structs inside generic structs, f64 twin region and long value copies |

## Left (2026-12-28, 753 of 753 lower byte-identical)

- Z1 compares `--tokens` only (the owner's choice on 2026-12-28): the rux `--ast` dump prints its node tables as they
  are (a generic struct as `fn m1_Arena()`, a struct literal as nested calls, the hidden `T: void` parameter,
  refined types as functions), the oracle prints its own AST, so 335 tests differed there by design.
- Z2v: since rulc runs the obligation generator (rux --oblig) and the kernel, 26 verify-refuse cases are refused
  there and their IR passes vfy. The oracle has no obligation generator; the gate counts these apart (OBLIG). Two
  `hand:` cases are skipped (their IR is written by hand, not by either compiler).
- `--no-check` on a refused program: rux skips the check (cfail) and goes on, sometimes with an operand that is
  not a number. The oracle copies that, also where it looks like a rux defect, so that the gate stays exact:
  - a refused value (a wrong `queue_put`, `io_select`, `io_cancelled` outside a worker, an index of a name that is
    no region) is the number 0 (`End 0`; until chore plan B5 both wrote the text of token 0 of the program, `End cap`);
  - `io_await` on a group reads the group as a future and uses it up, so the `group_await` after it writes nothing.
- Found on the way (a valid program, not covered by any test before): a `switch` on a union region covers only the
  tags of its arms (`lo..hi`, the scrutinee minus `lo`), as any switch in rux; the oracle had a table over all tags.

## The gate on 2026-12-28 (`rux/check_rux_zig.sh`, full run): `rux-zig gate: ok`

- Z0 unit tests pass. Z1 `--tokens` the same on all 753 tests.
- Z2 lowering: 753 of 753 the same, and the 21 `nocheck` cases. Z2v: 24 rejected by vfy, 26 refused by the
  obligations of rulc, 2 hand-written, 0 accepted. Z3 proof lines: 754 of 754. Z4: 138 of 139 coverage rows (one row
  has only a corpus file).
- Z5a source mutants: 2882 mutants, 5762 runs the same (3661 accepted, 2101 rejected by both), 0 different. Two runs
  are known rux defects (`err_ffi_form` under `--no-check`: rux exits 71 with no message).
- Z5b proof-line mutants (3788 of 18443 accepted by vfy, listed in `rux/build/rux_zig_gaps.txt`):

  | Rule | Mutation | Accepted | Reading |
  |---|---|---|---|
  | loop_bound | hi up / hi down | 1365 / 1469 | to check whether the backend enforces the bound itself |
  | region_decl | hi up / lo up / hi down | 792 / 78 / 68 | hi down is a candidate hole: a smaller region than the code uses |
  | depth_bound | hi up / hi down | 3 / 3 | the depth is counted at run time |
  | slice_bounds, gather_bounds | lo, hi, witness | 5 + 3 | pipelines: candidates |
  | region_index_in_bounds | hi down | 1 | a stronger claim than needed; candidate |
  | const_data_in_bounds | hi up | 1 | `data_bound`: 9 is still inside the 11 bytes, not a hole |

  None of these is confirmed as a hole yet; each candidate needs a program that the mutated proof lets through and
  that then reads or writes outside its memory.
