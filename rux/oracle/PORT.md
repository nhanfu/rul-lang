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

## Left, by the number of tests that need it

- modules and packages (`use`, `part`, the standard library): 276 tests use a module
- records as values, `struct`, tagged unions, arrays as fields, linear and opaque structs
- the Io model of rux-io.md and rux-io-v2.md: Io handles, io_async/io_concurrent/io_await, groups, select,
  evented, cancellation, coroutines, queues
- SysResult and the errors of file calls as values (error-handling.md R7')
- contracts: requires, ensures, invariant, forall, pure fn, `result`
- generics and traits, refined types (`type NAME = T where E`), region parameters, `Fin N`
- the compile errors of all of the above (163 `err_*` tests)
