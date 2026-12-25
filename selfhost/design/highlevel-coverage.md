# Rux: plan to cover every Rul feature

> **Status note (end of the Rux work).** Superseded: the phase plan and task cards below (T0-T18, P1-P4, C1-C6, "ZoneMap / multi-column: inventory in C6 first; not in the ISA card") describe the work before it was done. All of them are implemented except: `proof` forms with explicit node indices (`block_sig`, `region_index_in_bounds`, `const_data_in_bounds`, `func_proof_base`), mask-region kernels and `@bound` on an index expression, which stay in `asm { }`. The ZoneMap inventory is decision 30 and needs no syntax. The current state is `rux-progress.md`, the language is the last section of `highlevel.md`, and the opcode/directive/proof table is `rux-coverage.md`.


Status: historical plan (see the note above); builds on `highlevel.md`.
Source of truth for features: `docs/rul_isa_card_v1.md` (105 opcodes `0x01..=0x92`, 14 proof rules,
directives), `docs/rul_v1_1_v1_2_rfc.md` (RLFX, FuncProofBase, record), `stdlib/*.rul`.

## 1. What "full coverage" means

Coverage is a measurable property, not a promise. Three rules:

1. **Opcode coverage.** Every opcode in the ISA card has a Rux form, and a test that compiles it.
   A script (`check_rux_coverage.sh`) extracts the opcode list from `asm.rul` and the opcode column
   of the matrix in section 4, and fails when one side has a name the other lacks.
2. **Directive and proof coverage.** Every directive (`cap`, `arena`, `data seg`, `br_table`,
   `call_table`, `chan`, `ffi`, `c_export`, `export`/`import`, `record`, `const`, `default`) and every
   `ProofRuleKind` is either derived by the compiler or has an explicit annotation (section 3).
3. **Corpus coverage.** Every program in the existing corpus (`selfhost/tests/**`, `tests/**`,
   `examples/**`, `stdlib/*.rul`) converts to Rux and compiles back to the **same `.rl` bytes**
   (section 2). The converter plus this gate is the proof that nothing is lost.

`asm { ... }` stays as an escape hatch, but the target is zero uses outside tests of the compiler itself.
A coverage report lists the remaining `asm` blocks per file.

## 2. Make the corpus do the testing: `rul2rux`

Before writing every language feature by hand, build a converter `.rul -> .rux` in Rul
(`selfhost/tools/rul2rux.rul`), two levels:

- **Level 0 (mechanical, 1:1).** One Rux statement per `.rul` line, same order, same names:
  `$x = Add $a $b` becomes `let x = a + b`; `Block/Loop/Br 0` become `block`/`loop`/`break`;
  directives become declarations. It does not fold or reorder, so recompiling gives identical bytes
  by construction. Anything without a Rux form yet becomes `asm { line }`. The gate is
  `rux(rul2rux(x)) == x` byte for byte on the whole corpus.
- **Level 1 (readable).** Folds a temporary into its single use only when evaluation order and
  node order stay identical (so bytes stay identical), turns `Block/Loop/BrIf/Br` into
  `while`/`break`, and groups `proof`/`func_region_effect` lines into the derived form. Names are kept.

Why this first: each new feature then gets its test corpus for free. The number of `asm { }` blocks
in the converted corpus is the progress bar, and it goes to zero as features land.

## 3. Design rules that apply to every feature

1. **Lowering is a table.** One Rux construct maps to one fixed `.rul` pattern. No optimizer.
2. **Attributes carry what `.rul` puts on `node`.** `@fg(1)`, `@pol(simd|l1|multicore|gpu)`,
   `@tok(read(0,1))` / `@tok(consume(0,1))`, `@proof(k)` attach to a statement. `default @fg(1) @pol(simd)`
   at module level is the compact `default` directive. When absent, the compiler emits the same
   defaults `asm` uses.
3. **The compiler owns proof numbering.** The "CRITICAL Proof Numbering Rule" (auto-appended proofs
   from `data seg`/`br_table`/`call_table`/`chan` shift later indices) disappears from user view.
   Users never write `proof=<k>`; the compiler allocates indices in file order.
4. **Derive a proof when it is decidable, annotate when not.** Annotation form:
   `@proof(rule=slice_bounds, lo=0, hi=4096)`. Raw proof lines remain through `asm { proof ... }`.
5. **Errors come from Rux, not from `vfy`.** Missing `LoopBound` without `DIVERGE`, arity above 4,
   more than 64 locals, more than 255 proofs per function window, `cap` missing for a used syscall:
   each is a Rux error with `file:line:col`, before any `.rul` is produced.
6. **Structured forms replace paired opcodes.** `lease r { }` replaces `RegionLease`/`RegionEndLease`;
   an FFI call replaces `RegionLease`, `FfiBuf`, `FfiCall`, `RegionEndLease`. Mismatched pairs cannot
   be written. This is the largest review win after naming.
7. **Parity mode.** `--effects=all` (default for ports) emits today's all-slots `func_region_effect`.
   `--effects=infer` narrows from the body. Ports use `all`, so `vfy` verdicts do not change.

## 4. Coverage matrix

Syntax is a proposal; names can change, the mapping cannot. "D" = proof derived by the compiler.

### 4.1 Scalar core and control flow (selfhost uses this most)

| Rul | Rux |
|---|---|
| `ConstI64`, `ConstF64`, `LocalGet/Set`, `local %x` | literals, `let`, `var`, assignment. Limit 64 locals, error beyond |
| `Add Sub Mul Div Rem` | `+ - * / %` |
| `BitAnd BitOr BitXor Shl ShrU ShrS` | `& \| ^ << >> >>s` (`>>` unsigned: 156 uses vs 3 signed) |
| `CmpGt CmpLt CmpEq CmpLtU` | `> < == <u`; `>=`, `<=`, `!=` lower to `MaskNot` forms from a fixed table |
| `MaskAnd MaskOr MaskNot` | `&& \|\| !` on `bool` |
| `Cast` | `i64(x) u8(x) f64(x)`, source and destination taken from the operand type |
| `Min Max Abs Sqrt Floor Ceil Ln Exp Fma` | `min max abs sqrt floor ceil ln exp fma(a,b,c)` |
| `Block Loop If Else End Br BrIf` | `block`, `loop`, `while`, `if/else`, `break`, `continue`, labels `'l: while`, `break 'l` |
| `LoopBound` proof (D from `@bound`) | `while c @bound(1024) { }`; without `DIVERGE` and without `@bound` is a Rux error |
| `BlockSig` proof | `block @sig(arena, pre, post, type)` |
| `BrTable` + `br_table` + `BrTableSpec` (D) | `switch x { 0 => { } 1 => { } else => { } }` (dense targets `0..N-1`; compiler emits nested `Block`s) |
| `Func Return Call CallArg` | `fn`, `return`, `f(a,b,c,d)`; `CallArg` inserted for args 3-4; arity above 4 is an error |
| `FuncSig` (D) | from the signature |
| `FuncRegionEffect` | default `all`; `effects(r1: owned->leased, r2)` annotation; `worker fn` implies `none` |
| `CallIndirect` + `call_table` + `CallTable` (D) | `fntable T = [f0, f1]`, `call T[idx](args)`. Compiler checks identical `FuncSig` and effect |
| `output` | `entry fn`; `output` emitted automatically |

### 4.2 Constants, records, data

| Rul | Rux |
|---|---|
| `const N = expr` | `const N = expr` (same folding rules) |
| `record Name { f: type }`, `Name.f`, `.SIZE`, `.ALIGN` | `struct Name { f: type }` with identical layout rules |
| hand-numbered `F_*`, `FN_*`, `G_*` blocks | `enum Frame { kind, hdr, res }` gives dense indices and `Frame.COUNT` (new sugar, lowers to `const`) |
| `data seg N "..."`, named `{ K = "..." }`, `K.off`, `K.len` | `data name { K = "..."; B = hex "0d0a" }` |
| `ConstDataLoad u8/i64`, `ConstDataLen` | `name[i]`, `name.i64[i]`, `len(name)` |
| `ConstDataInBounds` (D when index is const; else `@bound`) | `name[i] @bound(hi)` |

### 4.3 Regions, ownership

| Rul | Rux |
|---|---|
| `region_decl` (D) | `region name: ty slot N min a max b [input\|output]` |
| `RegionNew Grow Len Load Store Free` | `new(r, n)`, `grow(r, d)`, `len(r)`, `r[i]`, `r[i] = v`, `free(r)` |
| `RegionIndexInBounds` (D for constant index below `min`) | `r[i] @bound(hi)` otherwise |
| `RegionLease/EndLease` | `lease r { ... }` |
| `RegionMove`, `RegionDrop` | `move(src, dst)`, `drop(r)` (compiler tracks Owned/Leased/Moved and errors before `vfy`) |
| `RegionColumn`, `RegionColumnStore` | `col(r, len)`, `store_col(r, len, v)` inside `kernel fn` |
| `default slab` stdlib handles | library code, no syntax needed |

### 4.4 Syscalls (all gated by `cap`)

Each builtin is 1:1 with its opcode; the region argument is passed by name; `CallArg` is inserted.

| Group | Builtins |
|---|---|
| Process, stdio | `sys_argc() sys_argv(i, r, off, max) sys_read(fd, r, off, len) sys_write(fd, r, off, len) sys_close(fd) sys_exit(code)` |
| Files, clock | `sys_open_at(dirfd, r, off, len, flags, mode) sys_stat(fd, r, off, len, flags, out, out_off) sys_clock(id)` |
| Network | `sys_socket sys_setsockopt sys_bind sys_listen sys_accept sys_connect sys_getsockname sys_sendto sys_recvfrom sys_epoll_create sys_epoll_ctl sys_epoll_wait sys_eventfd` |
| Constants | a prelude with `AT_FDCWD`, `O_*`, `AF_*`, `SOCK_*`, `EPOLL*`, `EFD_*` |

`cap auto`: the compiler computes the minimal `cap` from the builtins used. A declared `cap` that is
narrower is an error; wider is a warning. A reviewer sees least privilege in the diff. `DIVERGE` is added for a loop without
`@bound` and for a call cycle without `@depth`, direct, mutual or through a `fntable` (highlevel.md, "Loops, recursion and
`DIVERGE`").

### 4.5 Concurrency

| Rul | Rux |
|---|---|
| `chan` + `ChanDecl` (D) | `chan name: slot N cap C kind i64` or `kind region<u8> max M` |
| `ChanSend TrySend Recv TryRecv RecvVal Close BindEventfd` | `send try_send recv try_recv recv_val close bind_eventfd` |
| `TaskSpawn TaskJoin TaskSelf SysCpuCount` | `spawn(worker, a, b)`, `join(h)`, `task_self()`, `cpu_count()` |
| worker constraints (no Input/Output regions, no leased) | `worker fn`; compiler checks and emits `slot=none` effect |

### 4.6 FFI and shared libraries

| Rul | Rux |
|---|---|
| `ffi N lib= sym= params= ret= worker_safe=` | `extern "libcrypto.so.3" fn SHA256(ro, i64, mut) -> void` (`worker_safe` flag) |
| `RegionLease`, `FfiBuf`, `FfiCall`, `RegionEndLease` | `SHA256(ro(in, 0, n), n, mut(out, 0, 32))`; `nul(r, off, len)`; `null`. Compiler orders lease and checks aliasing |
| `c_export` + RLFX | `c_export fn rul_scale_sum(buf_ro(0), i64) -> i64` writes its result into the library's own region; `c_export fn rul_scale_sum_get(i64) -> i64` reads it back. `buf_mut` is refused at build time in a `--shared` library |
| `cap FFI` | from `cap auto` |

### 4.7 Modules

| Rul | Rux |
|---|---|
| `export func/region/chan` | `export fn`, `export region`, `export chan` |
| `import func/region/chan` + stub proofs | `import fn math::add1(x: i64) -> i64` (compiler emits `func_sig` and effect) |
| `rul link --stdlib vec` | `use stdlib::vec` reads an interface file generated from the stdlib `.rul` exports; linking stays `rul link` |
| `FuncProofBase` | emitted by the linker as today; Rux warns near 255 proofs per function |

### 4.8 Columnar dataflow (Tier A, `arena` and `node`)

This is the part where `.rul` is already close to dataflow. Rux keeps a pipeline form, not scalar
`fn` syntax:

```
arena in0: f64x8 len 4096 [mut] [align 64] [ver 1]

pipeline @pol(multicore) @fg(1) {
  let x = in0
  let m = x > 100.0
  let s = select(m, x * x)
  let r = sum(s)
  output assert_finite(r)
}
```

| Rul | Rux |
|---|---|
| `ArenaInput`, `tok=read(a,v)` (D: compiler tracks version) | name of the arena |
| `ArenaMutate`, `tok=consume(a,v)` (D) | `in0 = expr` on a `mut` arena; version advances automatically |
| `ArenaSlice` + `SliceBounds` (D for constant bounds) | `x[lo..hi]` |
| `Gather` + `GatherIndexInBounds` | `gather(target, idx) @bound(max)` |
| `FilterCompact`, `SelectZero` | `compact(mask, v)`, `select(mask, v)` |
| `ReduceSum/Max/Min` | `sum max_of min_of` (name collisions with scalar `min`/`max` resolved by operand type) |
| `RingEnqueue`, `AssertContract` | `ring_enqueue(x)`, `assert_finite(x)` |
| `fg`, `pol` per node | `@fg`, `@pol` per statement or per `pipeline` |
| lanes `f64x1/x4/x8`, `maskx*` | type annotations `f64x8`, `mask8`; inferred from arena lane when absent |
| ZoneMap / multi-column | inventory in C6 first; not in the ISA card, so confirm in `src/` before designing syntax |

## 5. Phases

Each phase ends with: new tests red then green, `rul2rux` corpus subset round-trips byte-identical,
`asm` blocks counted in the coverage report.

| Phase | Content | Corpus gate |
|---|---|---|
| **C0** | = P1 of `highlevel.md`: scalar core, control flow, `fn`, `let/var`, `lines.rux` | `tests/rux/*` |
| **C1** | `rul2rux` Level 0 (everything not covered becomes `asm { }`); coverage report script | whole corpus round-trips, mostly `asm` |
| **C2** | 4.2 constants, records, data, `enum`; 4.3 regions without leases | `selfhost/cli.rul`, `tests/x64/*` scalar subset |
| **C3** | 4.1 remainder: `switch`, `fntable`, labels, `@bound`, `@sig`; derived `FuncSig`, `LoopBound` | `check_vfy` corpus |
| **C4** | 4.4 syscalls and `cap auto` | `tests/x64/io.rul`, `files*.rul`, net tests |
| **C5** | 4.3 leases, move, drop, ownership tracking; 4.6 FFI and `c_export` | `v09_ffi*`, `v11_rlfx*` programs |
| **C6** | 4.5 channels, tasks, `worker fn` | `v08_*` programs |
| **C7** | 4.7 modules, `use stdlib::*`, interface files; port `stdlib/*.rul` | link tests, stdlib suites |
| **C8** | 4.8 columnar pipelines (after the ZoneMap inventory) | `tests/*` Tier A, `bench/` programs, `examples/` |
| **C9** | `rul2rux` Level 1 (readable port); port `selfhost/*.rul` file by file; `asm { }` count reaches zero | goldens unchanged |
| **C10** | `rux` rewritten in Rux; seed; bootstrap with four tools, stage 2 == stage 3 | bootstrap |

Order rationale: selfhost needs C0 to C3 to start porting; C4 to C7 are needed to port the rest of the
selfhost and stdlib; C8 is last because it is the least used by selfhost but is Rul's headline feature.
If columnar programs matter sooner, C8 can move before C5; nothing else depends on it.

## 6. Risks specific to full coverage

- **Syntax surface grows fast.** Mitigation: every construct must map to one table row; no construct
  without a corpus program that needs it.
- **Derived proofs weaker than hand-written ones.** Mitigation: derive only when decidable; otherwise
  `@bound`/`@proof`. Gate: `vfy` never rejects something the hand-written version passed.
- **Name collisions** (`min`/`max` scalar vs reduction, `select`, `sum`). Resolved by operand type;
  ambiguous cases are errors.
- **Level 1 folding changing node order.** Folding runs only when order is provably preserved; the byte
  gate catches mistakes.
- **Target set.** Backends (x86_64, AArch64, macOS, Windows) consume `.rl`, so Rux needs no target
  syntax. Target stays a build flag.
- **Work size.** The compiler in `.rul` form will be large. Mitigation: C0 to C3 compiler is
  throwaway scaffolding; real features are rewritten in Rux at C10.

## 7. Decisions needed (superseded by section 8 where marked)

1. Approve Level 0 `rul2rux` right after C0 (recommended): it makes every later phase testable.
2. Approve `cap auto` as default, with a declared `cap` allowed only to match or narrow.
3. Approve `lease r { }` and the FFI call form that hides `FfiBuf`/lease pairing.
4. Confirm `>>` unsigned and `>>s` signed, `<u` unsigned compare.
5. Columnar pipeline syntax in 4.8 is a first sketch; confirm direction or ask for another style.

## 8. Decisions recorded

1. Compiler is written in Rul (`selfhost/rux.rul`), a fourth bootstrap tool. No Rust.
2. Pipeline stays `rux -> .rul -> asm -> .rl -> vfy -> x64`. Measured on the selfhost sources (largest:
   `vfy.rul`, 9838 lines): `asm` 31 ms, `vfy` 13 ms, `x64` 6 ms. Skipping `.rul` would save at most the
   text step; direct machine code is rejected (loses `vfy`, four backends, byte-identical gate).
   A later `--emit=rl` flag (binary writer, same lowering table) is allowed; not scheduled.
3. Safety stays in `vfy`. `rux` is untrusted. Every `rux` output, including `asm { }` and `@proof`, goes
   through `vfy`.
4. `rux check` is a source-level pass (phase C0b below). Gate: on the whole corpus, a program that
   `rux check` rejects must also be rejected by `vfy` (no false positives). Misses are tracked, not blocking.
5. `@bound` and `@proof` do not elide runtime bounds checks until `src/verifier.rs` is read and shown to
   verify them (task T0).
6. `rul2rux` Level 0 right after C0. `cap auto` default. `lease r { }` and the FFI call form.
   `>>` unsigned, `>>s` signed, `<u` unsigned compare. (Items 1 to 4 of section 7 are approved; item 5,
   columnar syntax, is still a sketch.)
7. Examples: `tests/rux/lines.rux` (verified through `rulc` as hand-lowered `lines.rul`) and
   `tests/rux/showcase.rux` (design only, not compilable).

## 9. Task cards (ready to assign)

Each card: goal, deliverable, gate. Order is a dependency order; cards on one line can run in parallel.

| ID | Task | Deliverable | Gate | Needs |
|---|---|---|---|---|
| T0 | Read `src/verifier.rs`; answer: does `vfy` check that an index is below a `RegionIndexInBounds`/`ConstDataInBounds`/`GatherIndexInBounds` `hi`, or only `hi <= len`? Also answer the 4 open questions in `highlevel.md` (`RegionGrow` args, untyped `Cast`, `End 0` vs `Return 0`, `region` slot numbering) | short note in `design/` | each answer cites file and line | none |
| T1 | Opcode inventory: count opcodes and directives used across `selfhost/**`, `tests/**`, `examples/**`, `stdlib/*.rul`; list what each phase must cover | table in `design/` | counts reproducible by a script | none |
| T2 | Lexer and parser for the C0 subset in `rux.rul` (`fn`, `let/var`, `if/while/loop/break/continue/return`, calls, scalar ops, `region`, `cap`) | `selfhost/rux.rul` part 1, AST dump mode | golden AST for `lines.rux` | T0 |
| T3 | Lowering for the C0 subset | `rux` emits `.rul` | `lines.rux` gives the same `.rl` bytes as `tests/rux/lines.rul` | T2 |
| T4 | Test gate script `check_rux.sh` and the first 10 feature tests (red then green) | `selfhost/check_rux.sh`, `tests/rux/*` | script green; each test has expected `.rul` and `.rl` | T3 |
| T5 | Bootstrap integration: build `rux` as a fourth tool, `rulc` accepts `.rux` | `bootstrap.sh`, `rulc` | stage 2 == stage 3 still holds | T3 |
| T6 | Source map: `# file:line` comments in output; map `vfy` error `node #n` back to the `.rux` line | `rux` and a small wrapper | a rejected program reports its `.rux` line | T3 |
| T7 | `rux check`, part 1: scope, `cap` against builtins, loop bound, arity and local limits | diagnostics with `file:line:col` | must-fail tests: `rux` rejects and the lowered `.rul` makes `vfy` reject | T3 |
| T8 | `rul2rux` Level 0 (1:1 converter) | `selfhost/tools/rul2rux.rul` | whole corpus round-trips to identical `.rl` (most via `asm { }`) | T3 |
| T9 | `rux check`, part 2: region ownership typestate with join at `if/switch` and back-edge at loops | diagnostics | no false positives on the corpus; use-after-move test | T7 |
| T10 | Regions, `data`, `const`, `record`, `enum` (C2) | compiler | `cli.rul` scalar subset round-trips | T3, T8 |
| T11 | `switch`, `fntable`, labels, derived `FuncSig` and `LoopBound` (C3) | compiler | `check_vfy` corpus subset | T10 |
| T12 | Syscalls and `cap auto` (C4) | compiler | `tests/x64/io.rul`, `files*.rul` | T11 |
| T13 | Leases, move, drop, FFI call form, `c_export` (C5) | compiler | `v09_ffi*`, `v11_rlfx*` programs | T9, T12 |
| T14 | Channels, tasks, `worker fn` (C6) | compiler | `v08_*` programs | T12 |
| T15 | Modules, `use stdlib::*`, interface files (C7) | compiler, generator of the interface files | link tests | T11 |
| T16 | ZoneMap and multi-column inventory in `src/`, then columnar `pipeline` and `kernel fn` (C8) | note, then compiler | Tier A programs | T1, T11 |
| T17 | `rul2rux` Level 1 and port `selfhost/*.rul` file by file (C9) | ported sources | goldens unchanged; `asm { }` count reaches zero | T8, T13 to T15 |
| T18 | Rewrite `rux` in Rux, check in seed (C10) | `rux.rux`, seed | stage 2 == stage 3 for four tools | T17 |

Suggested first batch: T0, T1, T2 in parallel. T3 and T4 follow. T5 to T9 can then be split across people.
