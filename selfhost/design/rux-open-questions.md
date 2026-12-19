# Rux: T0 answers and recorded decisions

Sources: `src/verifier.rs` (Rust reference verifier), `selfhost/asm.rul`, `docs/rul_isa_card_v1.md`.
Every answer below was also checked with the real tools (`selfhost/build/asm`, `vfy`, `inspect`).

## T0.1 What does `vfy` check for `RegionIndexInBounds`, `ConstDataInBounds`, `GatherIndexInBounds`?

It checks the index, not only `hi <= len`.

- `RegionIndexInBounds`: `src/verifier.rs:4072-4105` (`verify_region_index_proof_on_slice`). The proof must be
  rule `RegionIndexInBounds`, `target == slot`, `lo == 0`, `witness == 0`, `0 < hi <= region min_len`, and the index
  node must carry a known non-negative upper bound `upper` with `upper < hi` (`:4099-4105`). Called from
  `:6653` and `:6729` (RegionLoad, RegionStore).
- `ConstDataInBounds`: `src/verifier.rs:4143-4195`. Same shape, with `hi <= segment len` and
  `upper + elem_bytes <= hi` (`:4175-4178`).
- `GatherIndexInBounds`: `src/verifier.rs:5587-5625`. Needs `witness == index node`, target arena match and
  `hi <= target arena length`.
- Where `nonneg_upper_bound` comes from: only constants (`:4850`, `ConstI64`), `BitAnd` of an `i64` with a non-negative
  constant (`:5307-5327`) and `ConstDataLoad` of a `u8` (`:7838`). A plain variable index has no bound, so a proof
  attached to it is rejected.

Consequence for Rux: `@bound` is verified by `vfy`, so it is safe to emit, but it only works for constant indexes or
`x & MASK` indexes. Until a port needs it, `rux` does not emit index proofs: every `r[i]` keeps its runtime bounds
check (decision 5 of `highlevel-coverage.md` stands). A later `r[i & 4095] @bound(4096)` form is possible.

## T0.2 `RegionGrow 1 1` arguments and failure

`RegionGrow i64x1 a=<slot> b=$delta` (`docs/rul_isa_card_v1.md` section 3.4). `src/verifier.rs:6522-6560`: `proof_idx` must be
0, the slot must be declared and in the function footprint, `b` must be an `i64` scalar, the lane must be `i64x1`.
`RegionGrow 1 1` is slot 1, delta 1. It appends `delta` zeroed elements and returns the new length. Growing past the
declared `hi` or failing to allocate traps with exit code 74 (`selfhost/README.md`, x64 backend section).

## T0.3 Untyped `Cast`

`$c = Cast $b` has no lane, so asm uses the default lane `i64x1` (isa card section 1.5, item 1: `i64x1` for every opcode
except the compare/mask ones and `ConstF64`). The destination is the lane, the source is the operand type.
Valid pairs (`src/verifier.rs:5465-5475`): `i64->u8`, `u8->i64`, `f64->i64`, `f64->u8`, `i64->f64`, `u8->f64`,
`bool(mask)->i64`. So `Cast $b` is `u8/f64/bool -> i64`, `Cast u8x1 $x` is `i64/f64 -> u8`, `Cast f64x1 $x` is
`i64/u8 -> f64`. Same-type casts are rejected, so `i64(x)` on an `i64` must emit nothing.

## T0.4 `End 0` versus `Return 0`

They are different node patterns. `inspect` on a test image shows `End 0` as `ConstI64 0; End in_a=<func> in_b=1`
and `Return 0` as `ConstI64 0; Return ret_val`. `End` closes the function (`src/verifier.rs:5959`), `Return` leaves it early
(`:7172`). Lowering: a `return` that is the last statement of the function body becomes `End <value>`; any other
`return` becomes `Return <value>`. A function without a value ends with a bare `End` and `witness=void` in `func_sig`
(checked: `Func`..`End` with no value, `Call f(3)` as a bare statement, both verify).

## T0.5 Region slot numbering

Slots are explicit and sparse is fine: `proof k rule=region_decl target=<slot>` with any slot in `0..63`, in any order
(checked with slots 5 and 2). `highlevel.md` open question 5 is resolved as: keep `slot N` explicit in `region`
declarations; Rux checks range and uniqueness. `func_region_effect` lists the declared slots.

## Facts about the tools that shape the lowering (checked)

- Labels (`$x`) and local aliases (`%x`) must be unique inside one function (`ERR sym: duplicate symbolic label`,
  `duplicate local alias`). Rux therefore suffixes repeated `let`/`var` names (`x`, `x__2`, ...).
- `$x = %i` is not accepted; a copy of a local is `$x = Add %i 0`.
- `%x = Op ...` and `%x = $t` and `%x = 5` are accepted (LocalSet forms).
- `ConstF64 1.5` is accepted without a lane.
- `asm --lines` prints the source line of every node, which `ruxc` uses to map `vfy` node numbers back.

## Decisions

1. Every `fn` is emitted as `export func` (asm needs the symbol table to resolve calls); `entry fn` adds `$e = Func` and the
   final `output $e`. The entry function is the 0-arity one marked `entry`.
2. `rux` is a two-buffer emitter: the header (cap, consts, region proofs, loop bounds, function table) and the body are
   separate buffers, written header first, so one pass can still add header lines.
3. `rux` has an AST (flat node region) so that `--ast`, `rux check` and later passes work on a tree. Lowering is a walk of
   the AST. A destination hint lets the last node of an expression carry the `let` or assignment target directly.
4. Checks are suppressed by `--no-check`, which lets the must-fail tests show that `vfy` rejects the lowered text too.
5. Statement comments are `# name:LINE`; `name` is the first command-line argument (default `<stdin>`).
6. Locals use stack-like slot reuse after a block ends; more than 64 live locals is an error.

## T8/T9 decisions

7. (replaced by decision 17 for function ids) `asm { }` raw text: header-class lines (cap, arena, const, record, export, import, data, br_table, call_table, chan, ffi, c_export, default, proof, func_region_effect and the bodies of their `{ }` blocks) go to the header, all other lines to the body; a statement-level `asm` always goes to the body. Raw proof numbers are independent of Rux's, and raw functions cannot be mixed with Rux functions (function ids would clash).
8. rul2rux level 0 converts only `cap`, simple `const` and the leading numbered `region_decl` proofs; everything else stays in one `asm { }` block (originals with `data`, `br_table`, `call_table` or `chan` lines stop region conversion so the order of the `.rl` image is kept).
9. Verifier facts found by experiment for T9: `RegionDrop` needs `min_len == 0`; `RegionMove` needs the destination to have `min_len == 0` and to be dropped or moved-from; every call and every `Return`/`End` needs all slots owned (`func_region_effect pre/post=owned` on all slots); at an `If` join both branch states must be equal unless a branch diverges; a loop back edge must restore the entry state (`LoopTypestateInvariantViolation`); `RegionNew` needs a dropped slot; entry return value is written to stdout as 8 bytes by the runtime.
10. Rux region builtins: `drop(r)`, `move(src, dst)`, `new(r, len)`; leases (`RegionLease`) are not exposed yet.
11. `RegionNew` on an owned region is accepted by vfy (checked), so `new(r, n)` has no typestate precondition; a moved region becomes owned.
12. A `Loop proof=k` index is the label plus the implicit proofs (one per `data seg`, `call_table`, and each `br_table` already emitted); `@bound` above 1000000 is rejected by vfy and by rux.
13. `CallArg` must directly precede SysOpenAt/SysStat; asm materializes literal operands between them, so rux makes every operand a node first. Keyed operands (`a=`, `d=`) must be nodes; positional literals are node references.
14. Cases of `switch` must be `0..N-1` in order (integer literals or enum members); the default is `else`; a switch lowers to `N+2` nested Blocks and a `br_table` directive.

## Batch A/B/C (cli.rul port, rul2rux level 1, T13): analysis and stop point

Measured on the 906 corpus files that `asm` accepts (scratch script, not committed): 44126 `$x = Op` body nodes, 3685 functions; in 2059 of those functions `func_region_effect` equals what rux derives (all declared slots, owned/owned); in `selfhost/cli.rul` all 465 are default. 90% of body nodes use an op that has a direct Rux operator or call form (Add Sub Mul Div Rem BitAnd BitOr BitXor Shl ShrU ShrS CmpLt CmpEq CmpLtU MaskNot Call RegionLoad ConstDataLoad Cast). `cli.rul` is generated (20465 lines) from 38k lines of parts by `cli/gen.py` (`@"..."` strings, `local` auto-init, function table, `msgs.txt`), so a Rux port has to replace the parts, not the generated file.

Constructs Rux lacks before `cli.rul` (or any hand-written `.rul`) can be reproduced byte for byte, in the order they would have to be added (each one a single fixed lowering, no folding):
1. `loop { ... }` body statements `break if x` / `continue if x` lowering to `BrIf` (the originals test a mask with `BrIf`, Rux lowers `if x { break }` to `If`/`Br`/`End`), and a `while` form whose condition is given by already-computed `let` names (the original computes the condition nodes first, then `MaskNot`, `BrIf 1`).
2. Operators with an exact single node: `CmpGt` (Rux swaps operands to `CmpLt`), `MaskOr`, `MaskAnd`, `CmpLe/Ge/Ne` as written nodes, `MaskNot` as `!` on a mask, `Cast` with every lane pair, `ConstI64`, `LocalGet`, `RegionLen` on data, `Min`, `Max`, `Abs`, float ops.
3. A way to name a local slot explicitly or reuse a slot (`local %x = N` out of declaration order); Rux assigns slots by declaration order.
4. A verbatim function header (`export func`, `proof auto func_sig`, `func_region_effect`) or `effects(...)`/`slot=none` so non-default effects survive; plus explicit function ids (Rux ids are definition order).
5. Statement-level `asm { }` inside a function already exists, but mixing Rux and raw functions in one file clashes on function ids (decision 7), so level 1 has to be all-or-nothing per file until item 4 exists.
6. Types: Rux rejects `i64 + bool`, `u8 + i64`; originals mix masks and integers freely through `Cast`, so a converter must emit the `Cast` nodes as `i64(x)`/`bool` conversions the Rux type rules accept, or fall back to `asm` for the statement.

Because 1 to 6 are language additions plus a function-body converter (an estimated 2000 lines of Rul that must itself pass the round trip on 1165 files), this batch was stopped before A (the cli port) and B (rul2rux level 1) were started, and C (T13) was not started because the order requires A and B first. Nothing was changed in the compiler or the converter in this batch.

## Step 1 decisions (language additions for the converter)

15. `break if c` / `continue if c` (with an optional label before `if`) lower to `BrIf c depth` and do not end the block; they replace a dedicated `while` form: an original `Block Loop cond.. MaskNot BrIf 1 .. Br 0 End End` is `loop { let ..; let stop = !done; break if stop; ..}`.
16. Exact nodes: `op_Name(a, b, ...)` is the node `Name a b ...` with no folding and no operand swapping (so `op_CmpGt`, `op_MaskAnd`, `op_MaskOr`, `op_MaskNot`, `op_ConstI64`, `op_Fma`, ...). The result type is bool for `Cmp*`/`Mask*`, f64 when the first operand is f64 (the lane ` f64x1` is added) or for ConstF64/Sqrt/Floor/Ceil/Ln/Exp/Fma, otherwise i64. Casts keep the existing explicit forms `i64(x)`, `u8(x)`, `f64(x)`; there is no valid Cast to bool, so no `bool(x)`. Rul has no CmpLe/CmpGe/CmpNe nodes, so `<=`, `>=`, `!=` stay `MaskNot` of the matching compare. Min/Max/Abs exist only for f64 in vfy; x64 does not support Max or Fma yet (found by running them).
17. Functions can carry `@id(N)` and `effects(none)` / `effects(slot N S->T)` / `effects(slots 0,1 S->T)` after the return type; they lower to the number in `export func name N` and to `func_region_effect` fields verbatim. `declare fn name(params) -> ret @id(N) effects(..)` registers a function that exists as raw text in an `asm { }` block (no header lines, no body). Names with `::` are one identifier and are not given the module prefix. With explicit ids and `declare`, Rux and raw functions can be mixed in a file; Rux functions without `@id` still get their definition index, so mixed files should give every Rux function an `@id`. Function ids must be dense `0..N-1` (vfy).
18. `var x @slot(N) = e` fixes the local slot (below 64); the same slot may be named twice; later automatic slots stay above the highest explicit one in that scope.
19. `fn f(..) @hdr { body }` emits only the body: the header lines (`export func`, proofs, effect) come from an `asm { }` block. This is the form rul2rux level 1 uses to convert a body while keeping the exact raw header. `entry fn` still prints `$entry__ =` and the `output` line, so the asm block must not contain `output`. A file with an `asm` block needs no `entry fn`.
20. Node-for-node body forms used by rul2rux level 1: `let x = op_Name(args)` is `$x = Name args`, `un_Name(args)` is `_ = Name args`, `st_Name(args)` is `Name args` (no result), `st_Loop(N)` is `Loop proof=N`; `st_Block()`, `st_End()`, `st_If(c)`, `st_Else()`, `st_Br(n)`, `st_BrIf(c, n)` are the structure nodes. `var x @slot(N)` without an initialiser is only `local %x = N`. `fn f(..) @label` prints `$entry__ = Func f` without the `output` line and without a header (the header and `output` stay in raw text). `declare fn` followed by a definition of the same name is allowed (the definition replaces the declaration and keeps the slot), so converted bodies may call functions defined later. Local slots must be at least the parameter count (the original raw text already satisfies this).
1e (type rules): no implicit conversion was loosened. `op_` intrinsics give bool for Cmp/Mask, f64 for float ops and i64 otherwise; masks become integers only through `i64(x)`. Satisfied by decisions 16 and 20.
21. rul2rux level 1 converts a function only when every body line has a Rux form (one statement per node, same names, same order) and its signature is all i64 (parameters and result). Operands that are not a plain `$name`, `%name`, `%N` (N below the parameter count) or integer become verbatim strings (`"u8x1"`, `"fg=0"`, `"G_POS"`), which Rux prints unchanged; a string operand has type i64. Names that clash (a `let` and a `var` with one name), that start a statement keyword, or look like `p<N>` with N below the parameter count make the function stay raw. Header lines stay raw (`@hdr`), so the `.rl` bytes are identical. Inside `@hdr` functions the assignment type check is off and `t<N>` names are not reserved, because the raw text is the authority there. `declare fn` is emitted for every function with an i64 signature when it is exported, so calls between converted and raw functions resolve.
22. FFI call form: only `ro` and `nul` regions are leased (vfy rejects a lease on a region that the same call writes with `mut`, and a write under a live lease); `mut` regions are passed as FfiBuf without a lease. Extern functions are table entries with flag 4 that print an `ffi N ...` header line and do not take a function id. The ffi result lane is i64x1 (f64x1 for `-> f64`), also for `-> void`. `null` is `ConstI64 0`. Jumps out of a `lease` block are not checked by Rux (vfy rejects them).
23. rul2rux level 2 (partial). A single-use `let` is written into its use when the use is a plain operand of the very next line (the last `End v` line included) and that line is not a `%x = $t` copy; the nested call then emits the same node at the same position (an operand is emitted before the node that uses it, left to right, and only one folded operand can be pending at a time). `If`/`Else`/`End` become `if c { } else { }` when the condition is a plain name that holds a mask (a `Cmp*` or `Mask*` result), or a folded one; any other `If` stays `st_If` with `st_Else`/`st_End`. A `local` inside an open `if` block keeps the function raw (Rux scopes end at `}`). Temporaries of `@hdr` functions are `$__tN` so they cannot meet raw labels. Not done in level 2: Block/Loop/BrIf/Br as `loop`/`while`/`break if` (needs the matching-End lookahead and depth bookkeeping), `$x = ConstI64 5` as a literal (a literal operand is a different node operand, so the `.rl` bytes change), `op_Cast` as `i64()`/`u8()` and `"i64x1"` string lanes as `buf[i]` (both need element types of the operands), region and `enum` names for `G_*` constants.

24. rul2rux stage R, finished. Loop idiom: a line range `Block`, `Loop`, ..., `Br 0`, `End`, `End` whose `Loop` is the immediate next line of the `Block`, whose last body line is `Br 0` and whose depth bookkeeping (If/Block/Loop open, End close) closes at exactly the Loop `End` followed by the Block `End`, becomes `loop { }` (`mark_loops` flags the five lines in region 11). `BrIf $m d` becomes `break if m` when d is 1 plus the number of enclosing structured `if` blocks, and `continue if m` when d equals that number, only when every frame between the jump and the loop is a structured `if` (a raw frame, another loop or any other depth leaves the line as `st_BrIf`). A bare `Br d` before an `End`/`Else` becomes `break`/`continue` by the same rule. The rest of the loop condition stays as lets, so no `while` is generated (the original has the exit test inside the body in any shape, and a `while` form would need the test hoisted, which can change the node order). `loop { }` without `@bound` is accepted in `@hdr` functions without `cap DIVERGE` (the raw header already carries the proof), and does not add CAP_DIVERGE to `cap auto` there. `op_Cast`: `Cast u8x1 x` and `Cast f64x1 x` become `u8(x)` and `f64(x)` when x is an i64 name, local, parameter or number; `Cast x` becomes `i64(x)` when x is a known mask or u8 name; unknown or f64 operands keep `op_Cast` (a Cast of an f64 value has no lane and keeps its bytes; `op_Cast` never adds ` f64x1`). Operand types are tracked from the let line (mask for Cmp/Mask, u8 for a `u8x1` lane, f64 for `f64x1` and ConstF64, else i64; unknown for verbatim operands). Typed region access: `RegionLoad lane N idx` is `r_N[idx]` and `RegionStore lane N idx v` is `r_N[idx] = v` when the region N was converted with `region r_N: T`, the lane matches T (u8x1/u8, i64x1/i64), the index is a plain i64 name/local/parameter/number or a Rux `const`, and for a store the value is a plain i64 (or u8 for u8 regions) operand; `op_RegionLoad("f64x1", ...)` is now typed f64 by its first string operand. Not done: the ConstI64 literal item (a literal operand is a different node operand, so the `.rl` bytes change); region names stay `r_N` because the raw text has no names (the converter has nothing to derive a name from), and `G_*` constant blocks stay as `const` lines (an `enum` would not change any use and the constants have gaps in cli.rul, so an enum is not derivable). Constant indices written as `G_X` strings in region accesses stay `op_RegionLoad(.., "G_X")` for now.

25. Modules (item 2). `import fn name::x(p: T) -> R` is a declaration-only function that prints `import func NAME ID` plus its `func_sig` proof (no `func_region_effect`); it takes a dense function id in declaration order, so imports should be declared first. `export region` / `import region name: T slot N min a max b` print `export region NAME SLOT` / `import region NAME SLOT` before the region proofs (region flag bits 4 and 8). A file with an `export fn` needs no `entry fn` and prints no `output` line (a link library). Names of modules are single `a::b` identifiers, so a link name with a dot (`hex.encode`) cannot be written yet. `default @fg(..) @pol(..)` is parsed and ignored (kept as a no-op item) until columnar nodes use it (item 8). `effects(...)` on normal functions was already done (decision 17). `export chan` waits for item 6. `use stdlib::X` is not a Rux keyword: rux reads only stdin, so interface text is made by `rul2rux --rxi < module.rul` (one `import fn` line per exported function whose signature is all i64) and prepended (`cat x.rxi prog.rux | rux`). The stdlib modules are written in the `node $x = Op` DSL, which rul2rux cannot read yet, so their `.rxi` files wait for item 11. `check_rux.sh` has two new markers: `.module` (skip the standalone vfy, the module is verified by `rul link`) and `.link` (line 1: the library test, line 2: text `rul run` must print for the linked program).

26. Floats (item 3). f64 values, parameters and results already worked; the builtins `sqrt floor ceil abs ln exp min max fma` lower to the `f64x1` node of the same name (arguments must be f64; `min`, `max`, `fma` take 2, 2, 3). Measured: the selfhost x64 backend (and tier0, a64) rejects all nine opcodes with `unsupported opcode`, not only Max and Fma, and vfy accepts them. So rux has a target switch: by default the builtins are an error naming the x64 backend; `--target=any` lowers them (vfy-only programs). `check_rux.sh` marker `.args` passes extra arguments (float_builtins uses `--target=any`, err_float_x64 uses none). The 15 raw cli functions were not blocked by f64 or non-i64 signatures (all are i64): the real causes were `Return` lines, `node $x = Op ... key=val` lines, and names that are Rux keywords or `p<N>` (`$p0`, `$asm`, `$fn`). Added: `Return v` as `return v`, `node` lines as `nd_Name("lane", "a=$x", ...)` (prints `node $x = Name ...`), and the suffix `_x` on such names (names do not reach the `.rl` bytes). Only `rl::bench_terr` stays raw (it assigns an undeclared local `%1`). `rul2rux --why` prints each line that stopped a function from converting.

27. Network syscalls (item 4). `sys_socket sys_setsockopt sys_bind sys_listen sys_accept sys_getsockname sys_connect sys_sendto sys_recvfrom sys_epoll_create sys_epoll_ctl sys_epoll_wait sys_eventfd` lower to the keyed `node $x = SysOp i64x1 a=.. b=..` form (printed with the `node` prefix; value operands are materialized into ConstI64 nodes, a region argument prints its slot) and need `cap NET` (64). Argument shapes: `sys_bind/accept/getsockname/connect(fd, region, off, len)`, `sys_sendto/recvfrom(fd, region, off, len [, region2, off2, len2])` (the optional address becomes the preceding `CallArg a= b= c=`, absent = `CallArg a=none b=none c=none`), `sys_epoll_ctl(ep, op, fd, events, data)` and `sys_epoll_wait(ep, region, off, maxevents, timeout)` (the last two values go into the preceding `CallArg a= b=`), `sys_epoll_create(flags)` prints `b=0`, `sys_eventfd(init, flags)`. The `accept` forms with `b=none c=none` are not expressible. Measured: the selfhost x64 backend rejects these opcodes (`unsupported opcode 8b`), so the programs are verified (vfy) but not run; the v07 goldens that run are lease-based and wait for item 5 (`lease` blocks with these calls). The constants prelude is the file `selfhost/rux/lib/net.rxi` (AF_INET, SOCK_*, SOL_SOCKET, SO_*, EPOLL_*); rux has no include, so it is prepended (`cat net.rxi prog.rux | rux`); `check_rux.sh` marker `.pre` does that.

28. FFI and export extensions (item 5). `fn ... @c_export("sym" [, "params" [, "ret"]])` prints `c_export K func=ID sym="sym" params=.. ret=..` before the other header lines (K counts the exported functions in order); params and ret default to the function signature (`i64`, `f64`, `void`), the explicit strings (`"buf_ro(3),i64"`) are verbatim, because buffer parameters have no Rux type. Extern calls may take up to 6 arguments: arguments 4 to 6 go into a `CallArg i64x1 proof=1 a= b= c=` node just before the FfiCall (absent = `none`). `extern ... -> T worker_safe` appends ` worker_safe=true` to the `ffi` line. `return`, `break` and `continue` that leave a `lease` block are a Rux error (vfy also rejects them); a loop entirely inside the lease block may still `break`. The `.conv` golden used for c_export is v11_rlfx_shared_lib_tests_011 (exit 0); the other v11_rlfx programs are rejected by vfy by design (they test the verifier), so they have no running golden. `.module` tests are now also checked with `rul check --module`.
