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

## Left (2026-12-28, 750 of 753 lower byte-identical)

- `mod_items`: two modules that declare a struct of the same name; struct names are not qualified by unit in the
  oracle (rux writes `m2_Point` and `m3_Point`).
- `struct_deep_generic`: a generic struct as a field of a generic struct (kind 4, words w6/w7), plain structs with
  f64 arrays inside a generic struct.
- `struct_value_arrays`: f64 arrays in a bound struct (the f64 twin of the shared region) and values of more than
  32 cells (the copy and clear loops of av_run, whose counter is named after the first generic struct).
- Z1 `--ast`: 335 tests differ. The rux dump prints its node tables as they are (a generic struct as `fn m1_Arena()`,
  a struct literal as nested calls, the hidden `T: void` parameter, refined types as functions); the oracle's dump
  prints its own AST. `--tokens` is the same on all tests.
- Z2v: since rulc runs the obligation generator (rux --oblig) and the kernel, 28 verify-refuse cases are refused
  there and their IR passes vfy. The oracle has no obligation generator; the gate counts these apart (OBLIG).

## The gate on 2026-12-28 (`rux/check_rux_zig.sh`, full run)

- Z0 unit tests pass. Z1 `--tokens` the same on every test; `--ast` differs on 335 (see above).
- Z2 lowering: 750 of 753 the same. Z3 proof lines: 751 of 754. Z4: 138 of 139 coverage rows (one row has only a
  corpus file).
- Z5a source mutants: 2882 mutants, 5764 runs; 260 differed on the first run, 122 after the fixes of the same day.
  The rest are mostly `--no-check` runs, where rux skips a check (cfailt) that the oracle still makes, and mutants of
  the three tests above.
- Z5b proof-line mutants (3755 of 18315 accepted by vfy, listed in `rux/build/rux_zig_gaps.txt`):

  | Rule | Mutation | Accepted | Reading |
  |---|---|---|---|
  | loop_bound | hi up / hi down | 1354 / 1458 | to check whether the backend enforces the bound itself |
  | region_decl | hi up / lo up / hi down | 781 / 78 / 68 | hi down is a candidate hole: a smaller region than the code uses |
  | depth_bound | hi up / hi down | 3 / 3 | the depth is counted at run time |
  | slice_bounds, gather_bounds | lo, hi, witness | 4 + 3 | pipelines: candidates |
  | region_index_in_bounds | hi down | 1 | a stronger claim than needed; candidate |
  | const_data_in_bounds | hi up | 1 | `data_bound`: 9 is still inside the 11 bytes, not a hole |

  None of these is confirmed as a hole yet; each candidate needs a program that the mutated proof lets through and
  that then reads or writes outside its memory.
