# Rux progress log

Update per task: status, commit, gate result, blockers. Run everything with `sh selfhost/bootstrap.sh && sh selfhost/check_rux.sh`.

| Task | Status | Commit | Gate | Notes |
|---|---|---|---|---|
| T0 | done | cbb1b06 | answers cite `src/verifier.rs` lines (`rux-open-questions.md`) | `@bound` is verified by `vfy` for constant and `x & MASK` indexes only |
| T1 | done | cbb1b06 | `selfhost/tools/rux/inventory.sh` reproduces `rux-inventory.md` | 1129 files, 285k lines |
| T2 | done | 1ba7a15 | `tests/rux/lines.ast` golden | lexer, parser, `--ast` |
| T3 | done | 1ba7a15 | `lines.rux` gives the same `.rl` bytes as `lines.rul` | lowering for the C0 subset |
| T4 | done | e591f8b | `check_rux.sh`: 10 tests (lines + 9 feature tests with expected `.rul`, `.rl` and program output) | `--bless` writes goldens; review the diff |
| T5 | done | e591f8b | `bootstrap.sh`: rux is the fifth stage tool (asm vfy x64 hdr rux), stage 2 == stage 3; `rulc x.rux out` works | |
| T6 | done | 9c4231c | `rulc x.rux out` reports a verifier error as `x.rux:LINE: ...`; `verr_recursion` test | uses `asm --lines` and the `# name:LINE` comments |
| T7 | done | 9c4231c | 11 must-fail tests (`.err`), 7 of them with `--no-check` output that asm or vfy rejects | scope, cap vs builtins, loop bound, arity, 4 params, 64 locals, types, 255 proofs |
| T8 | done (level 0) | b684734 | `check_rul2rux.sh`: files=1151 ok=904 fail=0 skipped=247 (asm rejects the original) converted_lines=4265 asm_lines=178867 | `cap`, `const` and leading `region_decl` proofs become Rux; the rest is one `asm { }` block |
| T9 | done (subset) | 0b5c250 | 31 rux tests pass (7 new: regmove, err_moved_use/join/loop/end/call/min; all must-fail ones also rejected by asm/vfy without the check) | typestate over `drop/move/new` only: use after move, if-join, loop back edge, call/return/end with a moved region; no leases yet. The rux check never runs on the `.rul` corpus, so the "no false positive on corpus" gate is covered only by the 31 Rux programs and the converted corpus (which is all `asm` blocks) |
| T10-T18 | not started | - | - | see final report |

| T9 corpus half | done | 5ac220f | `rux --check` on the output of rul2rux for all 860 corpus files with converted lines: ok=860 bad=0; on the 24 positive tests/rux programs: no failure | converted content is only cap/const/region declarations, so this half is weak by construction || T10 | done (no index elision) | see git log | 34 rux tests; `port_vfy` (vf::b8, putc, puts, putin, dec with the original bodies from vfy.rul) gives the same `.rl` bytes as the hand file `port_vfy.hand` | `record` (verbatim, layout is asm's), `enum` (consts `Enum_member`, `Enum.COUNT`), `data name { K = "..." / hex "..." }` (one segment per group in order, `K.off`/`K.len`, `name[i]` = ConstDataLoad u8), dotted identifiers, `free`. Loop proofs are offset by the number of data groups (asm adds an implicit proof per data segment). NOT done: `r[i & MASK] @bound(N)` and constant-index elision (every index keeps its runtime check), `name.i64[i]`, `len(data)`, `record` field validation, the cli.rul port |
| T11 | done (see notes) | bde2747 | 38 rux tests (switch, err_switch, err_label, err_fntable new); `check_rul2rux.sh`: files=1157 ok=908 fail=0 skipped=249 converted_lines=4376 asm_lines=180937 | `switch` (cases must be 0..N-1 in order, integer or enum member, dense `br_table` directive + nested Blocks), `fntable T = [f, g]` + `call T[i](args)` (`call_table`, CallIndirect, max 2 args, one signature), labels `'l: while/loop`, `break 'l`, `continue 'l`, `>>s`, `<u`, 4-parameter calls were already in. Implicit proofs (data seg, br_table, call_table) shift `Loop proof=` indices: handled by offsetting. Header order is now consts, regions, data, call_table, raw lines. rul2rux level 1 here = `data seg N {` blocks become `data dN {` while no raw line has been emitted yet; function bodies stay raw. NOT done: converting function bodies (rul2rux level 1 proper), switch typestate beyond the join check, `@bound` on `while` already existed |
| T12 | done (no network builtins) | 6033851 | 45 rux tests; the Rux ports of tests/x64 io.rul, files.rul, files_ro.rul, files_wo.rul, files_nostdio.rul (`x64_*.rux` with `.gold`) reproduce stdout, stderr and exit code of every golden case in golden/x64/cases.txt (5 cases each) | `sys_open_at(dirfd, r, off, len, flags, mode)`, `sys_stat(dirfd, r, off, len, flags, out, out_off)`, `sys_fstat(fd, out, off)` lowered with the CallArg (operands are made value nodes first, vfy needs CallArg directly before the op); prelude constants AT_FDCWD, AT_SYMLINK_NOFOLLOW, O_*, CLOCK_*, STDIN/STDOUT/STDERR emitted only when named; `cap auto` (header `cap 0x...` patched after lowering; computed from builtins used plus DIVERGE for unbounded loops and direct recursion; any-of capabilities pick STDIO, else FS_READ, else FS_WRITE); a wider explicit `cap` gives a warning on stderr (not for programs with `asm` blocks), a narrower one the existing missing-capability error. NOT done: sys_socket/setsockopt/bind/listen/accept/connect/getsockname/sendto/recvfrom/epoll_*/eventfd builtins and their constants, mutual recursion detection for `cap auto` |
| T12b showcase | done | (this commit) | `tests/rux/showcase.rux` (module, cap auto, const, record, enum, data, regions, `fntable`/`call`, `switch` in a labeled `loop`, file syscalls, `drop/move/new`, `@bound` only on loops, indexes masked with `& 31` / `& 15`) compiles in `check_rux.sh`, passes vfy and runs (usage exit code 2 without arguments) | Index `@bound` is gone from it: vfy proves only constant or `x & MASK` indexes (T0). |
| Moved out of `showcase_future.rux` (deleted): `default` and the `extern` SHA256 call are in `showcase.rux` (it runs on x64); `chan`, `worker fn`, `spawn`/`join`, `try_recv`, `import fn`, float builtins and `worker_safe` extern are in `showcase_conc.rux` (vfy only, `.module`, `--target=any`: the x64 backend lacks them); `kernel fn` with `col`/`store_col` is `kernel_scale.rux`. Still not implemented: postfix `@bound` on an index, `name.i64[i]`/`len(data)` forms. | - | - | - |
| Step 1a-1e | done | see git log (1a, 1b, 1c, 1d x2, 1e) | 53 rux tests; each new form has a hand-written `.hand` or `.rul` reference | `break if`/`continue if`, `op_Name` exact nodes, `var x @slot(N)`, `@id`/`effects`/`declare fn`/`@hdr`/`@label`, verbatim operand strings, `un_`/`st_` forms; see decisions 15-20 |
| B rul2rux level 1 (function granularity) | done | (this commit) | `check_rul2rux.sh`: files=1173 ok=922 fail=0 skipped=251 converted_lines=91351 asm_lines=97798 (level 0, same corpus rule: 4487 / 182777); `rux --check` on the converted corpus: 599 vfy-accepted programs, 0 rejected | a function is converted when every line has a form and its signature is all i64; everything else stays raw in an `asm { }` block between the converted functions; 33k of the remaining raw lines are `node` DSL lines of one file |
| R rul2rux level 2 (partial) | done (partial) | (this commit) | `check_rul2rux.sh`: files=1178 ok=925 fail=0 skipped=253 converted_lines=92421 asm_lines=98432; cli.rux lines containing op_: 4062 to 3130, st_: 4295 to 1952, un_: 111 to 111 (16861 lines instead of 19817); `rux --check` over 602 vfy-accepted converted programs: 0 rejected; check_cli_rux 130/0 | folding of single-use temporaries and `if/else` (decision 23). STOP POINT: loops, literals, casts, typed region access and `enum`/region naming of Stage R are not done; Stages L, C, P, S and D are not started |
| A cli.rux (partial) | done (partial) | (this commit) | `selfhost/cli.rux` = `rul2rux < cli.rul` (449 of 467 functions are Rux functions; 14543 converted lines, 4328 raw); `check_cli_rux.sh`: cli.rux is current, `rux --check` accepts it, `.rl` bytes equal asm of cli.rul, and the `rul` built from cli.rux passes `check_cli.sh` (130 same, 0 different) | The port is of the generated `cli.rul`, not of the parts `cli/*.rul` (those use gen.py sugar: `@"..."`, auto-init locals, the function table). Unported (kept raw): rl::open_path, assemble, open_check, fe_part, fmul, fdfrac, sp_child, fmte, bench_terr, fz_num, fz_mmeta, load_arenas, synth, cm_item, at_name and the entry `$entry = Func rl::main` (its label is not `$entry__`; f64 or non-i64 signatures for several). |
| B rul2rux level 1 | not started (blocked) | - | before: converted_lines=4475 asm_lines=182217 (unchanged) | same blocker; the false-positive run of `rux --check` on a converted corpus has nothing new to run on (the level 0 run found 0 of 860) |
| T13 | done (subset) | (this commit) | 60 rux tests; `ffi_sha` (hand-written `.hand` bytes; stdout, stderr and exit code equal golden/conv v09_ffi_aot_tier0_tests_005) and `ffi_mix` (strlen via `nul`, hypot f64, a no-argument call; equal golden 003) pass through the new `.conv` marker of check_rux.sh; must-fail: err_lease_write, err_ffi_alias, err_ffi_lease_mut (all three also rejected by vfy as MutationUnderLiveLease when compiled with --no-check) and err_ffi_form (no raw form); `lease_ok` runs | `lease r { }`, `extern "lib" fn name(ro, i64, mut, nul, f64) -> ret` (at most 3 arguments, since FfiCall has 3 operand slots), the call form `f(ro(r, off, len), n, mut(r, off, len), nul(...))` that emits RegionLease for each distinct ro/nul region, FfiBuf per pointer, FfiCall, RegionEndLease in reverse order, `null` (ConstI64 0), `cap auto` includes FFI. Checks: a write, drop, move, new, grow or free of a leased region; a mut buffer on a leased region or on a region also passed ro in the same call. NOT done: break/continue/return out of a lease block (left to vfy), `c_export`, worker_safe, more than 3 FFI arguments, the Rust-side v11_rlfx programs |


## Readability sample (Stage R, level 2)

Produced by `rul2rux` from `vfy.rul` and `cli.rul`; byte-identical `.rl`.

`vf::putc`

```
fn vf::putc(p0: i64) -> i64 @hdr {
  let n = op_RegionLoad("i64x1", 2, "G_ERRL")
  if op_CmpLt(60000, n) {
    st_Return(0)
  }
  un_RegionGrow(1, 1)
  st_RegionStore("u8x1", 1, n, op_Cast("u8x1", p0))
  st_RegionStore("i64x1", 2, "G_ERRL", op_Add(n, 1))
  return 0
}
```

`vf::dec`

```
fn vf::dec(p0: i64) -> i64 @hdr {
  var q @slot(1)
  q = 0
  var r @slot(2)
  r = 0
  if op_CmpLt(p0, 0) {
    q = op_Div(op_ShrU(p0, 1), 5)
    r = op_Sub(p0, op_Mul(q, 10))
  } else {
    q = op_Div(p0, 10)
    r = op_Sub(p0, op_Mul(q, 10))
  }
  if op_CmpLt(0, q) {
    vf::dec(q)
  }
  vf::putc(op_Add(r, 48))
  return 0
}
```

`rl::do_build (first 40 lines of 265)`

```
fn rl::do_build(p0: i64) -> i64 @hdr {
  var e @slot(1)
  e = 0
  var tmp @slot(2)
  tmp = 0
  var t0 @slot(3)
  t0 = 0
  var mode @slot(4)
  mode = 0
  var exe @slot(5)
  exe = 0
  var rlo @slot(6)
  rlo = 0
  var stem @slot(7)
  stem = 0
  var rc @slot(8)
  rc = 0
  var t1 @slot(9)
  t1 = 0
  var t2 @slot(10)
  t2 = 0
  var hsz @slot(11)
  hsz = 0
  e = rl::entry(op_RegionLoad("i64x1", 2, "G_FILE"), 0)
  st_RegionStore("i64x1", 2, "G_FILE", e)
  st_RegionStore("i64x1", 2, "G_JSON", 0)
  t0 = rl::now()
  tmp = rl::load(e)
  st_RegionStore("i64x1", 2, "G_IMG", tmp)
  let sh = op_RegionLoad("i64x1", 2, "G_MODE")
  let shy = op_CmpEq(sh, 1)
  mode = op_Shl(sh, 1)
  if op_CmpEq(op_RegionLoad("i64x1", 2, "G_OPT"), 1) {
    if op_CmpEq(sh, 0) {
      st_RegionStore("i64x1", 2, "G_VPRE", 1)
    }
    rl::verify(e, tmp, mode)
    rl::c_reset()
    rl::c_const("K_S38.off", "K_S38.len")
    rl::c_tool("K_S124.off", "K_S124.len")
```

## Stage R, item 1 (loop idiom, casts, typed region access)

Gate: check_rul2rux files=1178 ok=925 fail=0 skipped=253 converted_lines=93176 asm_lines=98606. cli.rux lines containing op_ / st_ / un_ : 2847 / 430 / 111 (level 2 before: 3130 / 1952 / 111); `loop {` 193, `r_N[..]` accesses 740, `i64(` 10, `u8(` 22, remaining `op_Cast` 81. check_cli_rux 130/0. See decision 24.

Housekeeping: `git status` showed no deleted tracked files (the earlier accidental removal hit only the untracked hdr_loop files, which were recreated and committed in 7468a9a). `stash@{0}` was the pre-fix WIP of item 1 made by my own `git stash; git stash apply`; its content is superseded by 7468a9a, so it was dropped.

## Item 2 (modules)

link_app + link_lib (`import fn`/`export fn`) and link_reg_app + link_reg_lib (`import region`/`export region`) link with `rul link` and print Output_i64=6 and 8; default_attrs parses `default @fg @pol`. `rul2rux --rxi` makes interface text. Open: stdlib `.rxi` (node DSL, item 11), dotted link names, `export chan` (item 6). See decision 25.

## Item 3 (floats, raw cli functions)

check_rux pass=69 fail=0; check_rul2rux files=1185 ok=932 fail=0 converted_lines=100097 asm_lines=92420 (was 98790); cli.rux lines containing op_ / st_ / un_ / nd_: 3154 / 108 / 114 / 19; one raw function left in cli.rux (rl::bench_terr) besides the entry. `rux --check` over 606 vfy-accepted converted programs: 0 rejected. See decision 26.

## Item 4 (network syscalls)

net_epoll covers all 13 builtins (vfy-accepted, bytes blessed); constants in rux/lib/net.rxi; check_rux pass=70 fail=0. See decision 27.

## Item 5 (c_export, FFI > 3 args, worker_safe, lease jumps)

New tests: c_export, c_export_exit (.conv), ffi_six, ffi_worker_safe, err_lease_return (.nocheck), err_lease_break. check_rux pass=76 fail=0. See decision 28.

## Item 6 (channels, tasks, workers)

New tests: chan_basic, chan_region, chan_try (.conv v08_chan_tests_018), err_worker_input, err_worker_ffi, err_spawn_plain. check_rux pass=82. See decision 29.

## Item 7 (ZoneMap inventory, kernel fn)

Docs: decision 30 (inventory), 31 (kernel design). Code: arena declarations, default fg/pol, kernel fn with column operators, reductions, select, assert_finite, float builtins on columns. Tests kernel_select, kernel_fma_sqrt, kernel_mul2 run on x64 and match the oracle goldens. check_rux pass=85 fail=0.

## Item 8 (columnar top level)

kernel_filter, kernel_gather, kernel_slices, kernel_mutate, kernel_masks (.gold, all oracle cases), index_mask. check_rux pass=91 fail=0. See decision 32. Not done: `pipeline` as its own form, `@bound` on indexes.

## Item 9 (switch, fntable, mutual recursion)

switch_dense, err_switch_dup, fntable_args, mutual_rec added; err_switch edited as explained in decision 33. check_rux pass=95 fail=0.

## Item 10 (showcase_future)

showcase_future.rux and its .skip are gone. showcase.rux gained `default @fg(1) @pol(simd)` and a real `SHA256` call in the hash state (this exposed a bug: `fntable` members printed the row index instead of the function id when an `extern` precedes them; fixed with the FN_ID / fn_dense rule). showcase_conc.rux (vfy only, `--target=any`) and kernel_scale.rux hold the rest; the x64 backend cannot run channels, tasks or floats outside columnar programs (decision 26/31).

## Item 11 (coverage)

New: `check_rux_coverage.sh` (rows=137 fail=0: 105 opcodes, 18 directives, 14 proof rules), `design/rux-coverage.md`, `kernel fn` with `col`/`store_col` over regions (kernel_region), `pipeline fn` rename, `len(data)` (data_len), chan_eventfd, pipeline_reduce (golden `tests/col/reductions.rul`).
rul2rux corpus classes (files / round trip ok / skipped by asm / converted lines / asm lines left):

| Class | Files | ok | skipped | converted | asm_lines |
|---|---|---|---|---|---|
| selfhost/tests/asm | 15 | 8 | 7 | 8 | 505 |
| selfhost/tests/conv | 535 | 503 | 32 | 799 | 10772 |
| selfhost/tests/x64 | 26 | 26 | 0 | 401 | 751 |
| selfhost/tests/col | 8 | 8 | 0 | 8 | 106 |
| selfhost/tests/rux | 67 | 67 | 0 | 1979 | 1159 |
| examples | 3 | 3 | 0 | 7 | 1210 |
| stdlib | 16 | 16 | 0 | 138 | 22727 |
| bench | 50 | 50 | 0 | 80 | 1450 |

(`tests/` at the repository root holds no `.rul` files.) The stdlib libraries stay in `asm { }` because they use explicit `proof N` numbering with `proof_N` operands, dotted region names and `export region`; the conv, col and example programs are columnar `node` programs. Both need the node-attribute converter path that is not done (decision 34).

## Item 12 (final check at the end of item 11)

bootstrap ok (asm 386913, vfy 502901, x64 305263 bytes, stage 2 == stage 3); check_rux pass=101 fail=0; check_rux_coverage rows=137 fail=0; check_rul2rux files=1215 ok=959 fail=0 skipped=256 converted_lines=103053 asm_lines=93300; check_asm same=15 diff=0; check_cli 130/0; check_cli_rux 130/0. `rux` (with check) over the 630 vfy-accepted corpus programs converted by rul2rux: 0 rejected (false positives: 0).

## Item 13 (node attribute forms, node programs)

`nd_Op(...) @fg @pol @tok @proof`, rul2rux node-program mode (decision 35). check_rul2rux: files=1217 ok=960 fail=0 skipped=257 converted_lines=136756 asm_lines=61207 (93300 before). asm_lines per class, before to after: stdlib 22727 to 1208, conv 10772 to 4726, rux 1159 to 1167 (the new test), examples 1210 to 197, bench 1450 to 217 (663 mid-way), x64 751 to 665, asm 505 to 28, col 106 to 28. `rux` with check over 631 vfy-accepted converted programs: 0 rejected.

## Stage P (port real sources)

Bootstrap: `bootstrap.sh` builds `rux` first in every stage and lowers each `<tool>.rux` that exists with it (stage 1 with the seed asm and `rux.s1`, stage 2 and 3 with their own `rux`); stage 2 == stage 3 holds for all five tools.

| File | Status | Gate | Raw lines left |
|---|---|---|---|
| cli | ported, cut over (`cli.rux`; Rul parts, gen.py removed) | `.rl` sha256 equal before the cut; check_cli 130/0, check_bench 94/0 | 1610 (5 `asm { }` blocks) |
| vfy | ported, cut over (`vfy.rux`; parts, gen*.py, diag.txt, msgs.txt removed) | `.rl` sha256 equal; check_vfy corpus 220/0, mutants 693/0 before and after; vfy binary 502901 bytes before and after | 1188 (4 blocks) |
| asm | ported, cut over (`asm.rux`; parts and generators removed, `asm/opcodes.txt` kept) | `.rl` sha256 equal; check_asm same=15 diff=0 | see `grep -c '^asm {' asm.rux` |
| x64 | ported, cut over (`x64.rux`) | `.rl` sha256 equal; check_x64 fixpoint ok (305263 bytes), programs 291 same / 0 different; check_windows, check_win_argc, check_windows_regions unchanged | 424 `asm { }` blocks |
| aarch64 (+ macos variant by `sed` on `const TARGET_DARWIN`) | ported, cut over (`aarch64.rux`; parts, gen.sh, effects.py removed) | `.rl` sha256 equal for both variants; check_aarch64 and check_macos output identical before and after | 246 blocks |
| tier0 | ported, cut over (`tier0/tier0.rux`) | `.rl` sha256 equal; check_tier0 30/0, check_tier0_f64 20/0 before and after | 226 blocks |
| tools/graph | ported, cut over | sha256 equal; check_tools graph json, dot, mermaid 241/0 each | 1 block |
| rux (Stage S) | rewritten as `rux.rux` (rul2rux of the generated `rux.rul`, same `.rl` sha256), cut over; `seed-rux/rux` added; parts and gen.py removed (gen.py moved to tools/rul2rux for rul2rux) | bootstrap stage 2 == stage 3 for rux, asm, vfy, x64, hdr; the Rux-built rux is byte equal to the seed; check_rux 102/0 | 6 blocks |
| tier2, opt, hdr, mcp, issue, wasm, tools/inspect, trace, autotune, decompile, link, rl_reader, rul2rux | not ported (Rul) | - | see below |

Not ported, with the reason for each: tier2 (`check_tier2.sh` edits a line of the Rul text of tier2.rul), rl_reader (assembled by the Rust test `tests/selfhost_rl_reader.rs` from `rl_reader.rul`), opt, hdr, mcp, issue, tools/inspect, trace, autotune, decompile, link, tier0x (each has Python or shell generators that build the Rul file from shared tables, `tools/tier0x` shares tables between trace and autotune; they need their generators translated before the Rul source can go), wasm (Rust-independent but outside bootstrap), rul2rux (generated by the sugar script, see the README). Each of these converts and round trips under check_rul2rux, so the cut-over is mechanical once the generator is replaced.

## Final numbers (items 14-20)

- bootstrap ok (asm 386913, vfy 502901, x64 305263 bytes), stage 2 == stage 3; `build/rux` is byte equal to `seed-rux/rux`; `selfhost/seed` untouched.
- check_rux 102/0, check_rux_coverage rows=137 fail=0, check_rul2rux files=1114 ok=950 fail=0 skipped=164 asm_lines=45863 (the corpus shrank because the Rul sources of the ported tools were removed), check_asm same=15, check_cli 130/0, check_cli_rux 130/0, check_bench 94/0, check_vfy 220/0/0 and 693/0/0, check_x64 fixpoint ok and 291/0, check_tier0 30/0, check_tier0_f64 20/0, check_aarch64 and check_macos structure ok, check_tools unchanged.
- `rux --check` false positives on vfy-accepted programs: 0.
- Not done: Rux forms for explicit proof indices (`block_sig`, index proofs, `func_proof_base`), mask-region kernels, idiomatic (operator) rewrite of the converted files, ports of the files listed as not ported above, rul2rux in Rux.

## Review fix: comments and names in the cut-over sources

The cut-over Rux sources were first generated without comments, with `p0..` parameters and `r_N` regions (found in review: vfy.rul had 617 comment lines, vfy.rux none). rul2rux now keeps comments and blank-line grouping, takes parameter names from the `# name(a, b)` comment in front of a function (or any earlier comment line of that form), and region names from a `#! regions ...` line that `selfhost/tools/rul2rux/port.sh` puts in front of the old text. All eight sources were regenerated from the last Rul text (`git show cf5a727:selfhost/<file>`; `05356dc` for rux.rul) by `port.sh NAME`, which also checks that `rux | asm` gives the same bytes as `asm` of the old text. Decisions 38 and 39 in `rux-open-questions.md`.

`sh selfhost/check_rux_comments.sh` (new) fails when a comment line of the old text is missing from the new source (counts and text). Result:

| File | old lines | new lines | old comments | new comments | raw lines in `asm { }` | `op_` lines | `st_` | `un_` | `nd_` | functions with a `p<N>` parameter left |
|---|---|---|---|---|---|---|---|---|---|---|
| vfy.rux | 15706 | 13072 | 617 | 617 | 1188 | 2513 | 127 | 14 | 42 | 36 of 425 |
| asm.rux | 11778 | 10049 | 418 | 418 | 1339 | 1698 | 36 | 21 | 54 | 51 of 275 |
| x64.rux | 8984 | 9082 | 421 | 421 | 2562 | 1022 | 22 | 11 | 17 | 41 of 208 |
| cli.rux | 20465 | 17597 | 1074 | 1074 | 1610 | 3154 | 116 | 132 | 21 | 64 of 461 |
| aarch64.rux | 3926 | 3955 | 224 | 224 | 535 | 529 | 17 | 9 | 24 | 31 of 122 |
| tier0/tier0.rux | 5589 | 5147 | 255 | 255 | 722 | 1282 | 53 | 21 | 37 | 22 of 112 |
| tools/graph/graph.rux | 1332 | 1318 | 57 | 57 | 163 | 3 | 0 | 0 | 20 | none (no functions) |
| rux.rux | 14514 | 10983 | 199 | 199 | 1205 | 2632 | 186 | 4 | 54 | 83 of 250 |

(`op_` etc. are `grep -c` line counts of the new source; they include lines inside comments and `asm { }` text.) All `.rl` bytes are the same as before; bootstrap stage 2 == stage 3, `build/rux` still equals `seed-rux/rux`.

rul2rux corpus classes after the fix (`check_rul2rux.sh` now prints them; files / ok / skipped / converted lines / asm_lines): asm 15/8/7/486/28, conv 535/503/32/7316/4726, x64 26/26/0/491/665, col 8/8/0/93/28, rux 68/68/0/1980/1167, examples 3/3/0/1023/197, stdlib 16/16/0/21673/1208, bench 50/50/0/1361/217, other (selfhost tools, tier2, opt, ...) 395/268/127/37478/37690; total files=1116 ok=950 fail=0 skipped=166 converted_lines=71965 asm_lines=45932. The class numbers did not change with the comment work (comments are not counted as asm lines). Before item 13: asm 505, conv 10772, x64 751, col 106, rux 1159, examples 1210, stdlib 22727, bench 1450.

Full check list (all green at the last commit of this section): `sh selfhost/bootstrap.sh`, `check_rux.sh`, `check_rux_coverage.sh`, `check_rul2rux.sh`, `check_asm.sh selfhost/tests/asm/*.rul`, `check_cli.sh`, `check_cli_rux.sh`, `check_vfy.sh`, `check_x64.sh`, `check_aarch64.sh`, `tier0/check_tier0.sh`, `tier0/check_tier0_f64.sh`, `tools/check_tools.sh`, `check_bench.sh`, `check_rux_comments.sh`, `check_rux_check.sh`.

### Open question for the owner

Is node-for-node generated Rux acceptable as the maintained source, or should the cut-over be reverted to the `.rul` files (Rux kept for new code only)? Nothing was reverted. Facts:

For keeping Rux as the source:
- One source per tool, no generators or Python in the build (vfy/gen.py, gen_dispatch.py, gen_diag.py, diag.txt, asm/gen*.py, aarch64/gen.sh, cli/gen.py and others are gone); `.rl` bytes are identical, so the tools behave the same.
- Comments are all kept (3265 comment lines over the eight files, checked by `check_rux_comments.sh`), names of constants kept, `var` names kept, region names in declarations and indexed accesses (`r_globals[G_ERRL]`), all parameters named from the signature comments in 1525 of 1853 functions (82 percent).
- Fewer lines (vfy 15706 to 13072, asm 11778 to 10049, cli 20465 to 17597, rux 14514 to 10983; x64 and aarch64 about the same): the `func_sig` / `func_region_effect` / `export func` lines and the `$tmp` nodes are derived or folded.
- rux itself is built from a Rux source and checked by the Rux tests; Rux checks (names, types, caps) run before asm.

Against (or neutral):
- Bodies are still node for node: about 12800 lines contain `op_X(...)`, 700 `st_`/`un_`, and 9324 lines stay as raw Rul text inside `asm { }` blocks (x64 2562, cli 1610, asm 1339, rux 1205, vfy 1188, tier0 722, aarch64 535, graph 163). A reviewer reads nested `op_Add(op_Shl(n, 2), k)` instead of the linear named nodes of the Rul text; the names of folded intermediate nodes are lost.
- Regions in raw ops (`un_RegionGrow(1, 1)`, `st_RegionStore("u8x1", 1, ...)`) still use slot numbers; at least one parameter of 328 of 1853 functions (18 percent) is still `p<N>` (no signature comment, or a name clash with a node name).
- The build now needs a second trusted binary (`seed-rux/rux`, 500 KB) next to `seed/asm` and `seed/x64`, and every stage builds `rux` first.
- Reverting is mechanical but loses the generator-free build: the Rul text and its generators are in git history at `cf5a727` (`05356dc` for rux), and `port.sh` shows the reverse direction only for the one-time conversion.

## Round 3: coverage closed, stdlib, final run

### New forms (decision 40)

`r[i] @bound(N)`, `group[i] @bound(N)`, `if c @sig(i64|f64) { a } else { b }`, mask columns in a `kernel fn` (`col`, `col4`, `col1`, `store_col` on a `bool` region). Each has a test whose expected bytes come from a hand-written `.hand` source (index_bound, data_bound, value_if, kernel_mask, kernel_mask8) and a must-fail twin that vfy rejects (verr_index_wide, verr_index_unbounded, verr_index_over_min, verr_data_wide, err_ifv_type with `--no-check`, verr_kernel_mask1; also verr_slice_range and verr_gather_range for the existing slice and gather forms). `check_rux_coverage.sh` now rejects a row whose test uses `asm { }`, `nd_`, `op_`, `st_` or `un_`, or whose test is a corpus program, unless the row is in the table "Documented without a Rux form" of `rux-coverage.md`: rows=137 documented_no_form=1 (func_proof_base, written by the linker).

### stdlib (item 18): not cut over, and why

The sixteen `stdlib/*.rul` files are not only selfhost sources. The Rust side embeds and serves their text (`stdlib_module_source` in `src/mcp.rs`, the `rul://stdlib/<name>` resources whose output is compared byte for byte in `selfhost/tests/wp-mcp`, and `src/compact_rul_tests.rs` assembles `stdlib/<name>.rul` by path), so deleting the `.rul` would break the Rust crate and change what the MCP server returns; keeping a generated `.rul` next to a `.rux` would be two sources. Their converted form is also the node level `nd_` transliteration (21673 converted lines, 1208 left in `asm { }`), which is not easier to review than the Rul text. The stdlib programs still round trip under `check_rul2rux.sh` (16 of 16). Cutting them over needs the Rust side to read `.rux` (or a build step that writes the `.rul`), which is outside the selfhost.

### One full run (this host, Linux x86_64)

bootstrap ok (asm 386913, vfy 502901, x64 305263 bytes, stage 2 == stage 3, `selfhost/seed` unchanged); check_rux pass=115 fail=0; check_rux_coverage rows=137 documented_no_form=1 fail=0; check_rux_comments ok; check_rux_check accepted_by_vfy=627 rejected_by_rux=0 (false positives of `rux --check`: 0; the corpus shrank from 631 because the Rul text of the ported tools is gone); check_asm same=15; check_cli and check_cli_rux 130/0; check_vfy corpus 220/0/0 (97 source-only) and mutants 693/0/0; check_x64 fixpoint ok and 291/0; check_tier0 30/0; check_tier0_f64 20/0; check_tools unchanged; check_bench 94/0; check_rul2rux files=1121 ok=955 fail=0 skipped=166 converted_lines=71990 asm_lines=45994.

PENDING-CI (cannot run here): check_aarch64 execution (28 programs, host is not AArch64), check_macos execution (12 programs), check_windows execution (12 programs), check_win_argc behaviour (want exit 40, 42, 43), check_windows_regions execution. Their structure checks pass: check_aarch64 structure ok, check_macos structure ok, check_windows structure ok, check_win_argc structure ok, check_windows_regions 2 ok, 0 failing.

### Plan phases

| Phase | Status | Note |
|---|---|---|
| C0 scalar core, `lines.rux` | done | T2 to T7 |
| C1 rul2rux level 0, coverage report | done | `check_rul2rux.sh`, `check_rux_coverage.sh` |
| C2 constants, records, data, enum, regions | done | |
| C3 switch, fntable, labels, `@bound`, `@sig`, derived FuncSig and LoopBound | done | `@sig` is the value `if` (round 3) |
| C4 syscalls, `cap auto` | done | |
| C5 leases, move, drop, FFI, `c_export` | done | |
| C6 channels, tasks, `worker fn` | done | |
| C7 modules, `.rxi`, link tests | done | the port of `stdlib/*.rul` is not done (see above) |
| C8 columnar pipelines, kernels | done | forms and tests; `bench/` and `examples/` programs convert only as `nd_` node programs |
| C9 rul2rux level 1, port of the selfhost sources | partly | eight tools cut over; raw `asm { }` lines 9463 at 7523e58, 6090 now (allowlist `check_rux_asm.sh`, decision 41); the count did not reach zero; tier2, opt, hdr, mcp, issue, wasm, inspect, trace, autotune, decompile, link, rl_reader, rul2rux and stdlib stay Rul |
| C10 rux in Rux, seed | done | `rux.rux`, `seed-rux/rux`, stage 2 == stage 3 for rux, asm, vfy, x64, hdr |
| T0 verifier questions | done | |
| T1 opcode inventory | done | `rux-inventory.md` |
| T2 to T6 parser, lowering, check script, bootstrap, source map | done | |
| T7, T9 `rux check` parts 1 and 2 | done | 0 false positives (627 programs) |
| T8 rul2rux level 0 | done | |
| T10 to T14 C2 to C6 | done | |
| T15 modules and `.rxi` | done | link tests in `tests/rux` |
| T16 ZoneMap note and columnar forms | done | decision 30 |
| T17 port and `asm { }` reaches zero | partly | the gate "asm count reaches zero" is not met: 6090 raw lines remain (decision 41) |
| T18 rux in Rux | done | |

### What is still raw Rul, and why

- In the eight cut-over sources 9324 lines are inside `asm { }` (vfy 1188, asm 1339, x64 2562, cli 1610, aarch64 535, tier0 722, graph 163, rux 1205). Of these 1449 are header lines kept with the original explicit numbering (`export func` with its id, `proof auto`, `func_region_effect`, `declare`: x64 661, aarch64 371, tier0 341, graph 74, others under 25); the rest are function bodies that rul2rux does not fold (`rul2rux --why` prints the first line that stopped each: a `local` declared after the first statement, an assignment whose operand is a constant name, tables written as `$x = Func` bodies).
- Tools not ported: tier2 (its check edits a line of the Rul text), opt, hdr, mcp, issue, tools/inspect, trace, autotune, decompile, link, tier0x (Python or shell generators build the Rul text), wasm, `rl_reader` (assembled by a Rust test), rul2rux (built from parts by `tools/rul2rux/gen.py`).
- stdlib: see above.
- Node programs in `bench/`, `examples/` and `stdlib/` convert as `nd_` calls.
- `func_proof_base`: the linker writes it.

## Session 2026-12-19: goals A to E

Starting point: HEAD 7523e58 with an uncommitted working tree (cut-over sources, rul2rux changes, `seed-rux/rux` replaced). The working tree was reviewed, not discarded.

Commits (each with its gate run before it):
- d72833f rux: compiler port, `default` directive emitted for fg=0, seed-rux refreshed (decisions 42, 43)
- c1268f7 rux: vfy, x64, asm cut over (asm/vfy/x64 binaries sha256-identical to HEAD)
- 546c791 rux: cli, aarch64, tier0, graph cut over (rux | asm sha256 equal to HEAD for each)
- next: `check_rux_asm.sh` (allowlist, decision 41), decisions 41-47, this section, converter WIP patch

Status by goal:
- A (remove `asm { }`): partly. 6090 raw lines remain (vfy 347, asm 916, x64 1895, cli 1622, aarch64 141, tier0 352, graph 165, rux 652), 22 blocks. The `rul2rux --why` histogram was not produced: `--why` reports only functions that fail conversion, and the extracted raw text gave no report. Next: find which input makes `--why` print (the `flush_why` path in `4_body.rul`), then fix the top reason.
- B (readability, op_ count below 25%): not started; counts in decision 46.
- C (port tier2, opt, hdr, mcp, issue, wasm, inspect, trace, autotune, decompile, link, tier0x, rl_reader, rul2rux): not started in this session.
- D (stdlib as `.rux`, `.rul` generated): blocked, decision 47 (text identity).
- E (this file, full run): done for the state of this commit (below).

Converter blocker (decision 45): the uncommitted `rul2rux` changes are saved as `selfhost/design/rul2rux-converter-wip.patch` (applies to HEAD with `git apply`). The next step is the export flag (slot 15 of the header row) plus a fix for the label header that does not put raw text inside the body; each step must keep `check_rul2rux.sh` at 955/0.

Full check run at the commit before this section (bootstrap stage 2 == stage 3, sha of cut-over binaries as in decision 41): bootstrap ok (asm 386913, vfy 502901, x64 305263 bytes); check_rux 115/0; check_rux_coverage rows=137 documented_no_form=1 fail=0; check_rux_comments ok; check_rux_check accepted_by_vfy=627 rejected_by_rux=0; check_rul2rux 955/0 (skipped 166, converted_lines 71990, asm_lines 45995); check_asm same=15; check_cli and check_cli_rux 130/0; check_vfy 220/0 (mutants 693/0); check_x64 fixpoint ok and 291/0; check_bench 94/0; check_rux_asm 6090 of 6090.

## Readability: `op_` calls as operators (decision 48)

`selfhost/tools/rul2rux/opfix.py` rewrites the calls that lower to one node with the same operand order: `op_Add(a, b)` is `a + b`, through `op_Sub - op_Mul * op_Div / op_Rem % op_BitAnd & op_BitOr | op_BitXor ^ op_Shl << op_ShrU >> op_ShrS >>s op_CmpLt < op_CmpLtU <u op_CmpEq == op_MaskAnd && op_MaskOr ||`, `op_MaskNot(a)` is `!a`, and `op_Cast(x)` / `op_Cast("i64x1", x)` is `i64(x)` (u8x1 and f64x1 likewise). Nested operands that are operator expressions are parenthesized. Comments, string literals and `asm { }` blocks are not touched. `op_CmpGt`, `!=`, `<=` and `>=` are not mapped (`a > b` lowers with swapped operands; the others are two nodes).

Proof: each mapping is a pair in `tests/rux/opfix` (the `op_` form and the operator form), checked by `check_rux.sh`: the pass output must be the operator text and both forms must give the same asm bytes (`opx_cmpgt` checks that they differ). Each converted file was gated by `sha256(asm(rux(old))) == sha256(asm(rux(new)))`, one commit per file. The asm bytes of every file are the same as at b11fdba:

| file | sha256 of asm (first 16 hex, before = after) | `op_` calls before | after | what is left |
|---|---|---|---|---|
| vfy.rux | 63c20f17d0f01077 | 3404 | 20 | unmapped names (`op_ConstDataLoad`, `op_RegionLen`, `op_ConstI64`, `op_Sys*`) |
| x64.rux | f4607270dfcff9b2 | 1301 | 18 | one `op_MaskAnd(u8, ...)` (line 1306, decision 48) and unmapped names |
| asm.rux | ecb4a8ee6690d84d | 2100 | 66 | unmapped names |
| cli.rux | acc52341680348f6 | 3958 | 61 | unmapped names |
| aarch64.rux | 2eb8634b09f0e9a4 | 721 | 18 | unmapped names |
| tier0/tier0.rux | ddcca56a286e83e6 | 1600 | 49 | unmapped names |
| tools/graph/graph.rux | 769ea164bd1d9622 | 0 | 0 | (no calls; the four `op_` tokens are local names) |
| rux.rux | cc0e8ecf3cc13fdf | 3954 | 39 | unmapped names, one `op_CmpGt` |

The counts are all `op_Name(` tokens in the file, comments included. Bootstrap is unchanged (stage 2 == stage 3, asm 386913, vfy 502901, x64 305263 bytes); the seeds (`seed/`, `seed-rux/`) are not touched.

Readability sample, `vf::dec` of `selfhost/vfy.rux`, before (b11fdba):

```
fn vf::dec(v: i64) -> i64 @id(3) {
  var q @slot(1)
  q = 0
  var r @slot(2)
  r = 0
  if op_CmpLt(v, 0) {
    q = op_Div(op_ShrU(v, 1), 5)
    r = op_Sub(v, op_Mul(q, 10))
  } else {
    q = op_Div(v, 10)
    r = op_Sub(v, op_Mul(q, 10))
  }
  if op_CmpLt(0, q) {
    vf::dec(q)
  }
  vf::putc(op_Add(r, 48))
  return 0
}
```

and after (HEAD):

```
fn vf::dec(v: i64) -> i64 @id(3) {
  var q @slot(1)
  q = 0
  var r @slot(2)
  r = 0
  if v < 0 {
    q = (v >> 1) / 5
    r = v - (q * 10)
  } else {
    q = v / 10
    r = v - (q * 10)
  }
  if 0 < q {
    vf::dec(q)
  }
  vf::putc(r + 48)
  return 0
}
```

## Round 4: finish the op_ pass, asm blocks, Rul-only tools

Gate for every commit: the full check list (bootstrap stage 2 == stage 3, check_rux, check_rux_coverage, check_rux_comments, check_rux_check, check_rul2rux, check_asm, check_cli, check_cli_rux, check_vfy, check_x64, check_bench) plus `sha256(asm(rux(F)))` of the file, equal before and after. Counts: word-bounded `op_Name(` tokens, comments included, `as::op_*` function names excluded. The full list takes about 2 min 20 s at HEAD.

| Step | File | op_ before → after | asm blocks before → after | gate |
|---|---|---|---|---|
| 1 | vfy.rux | 15 → 0 raw calls (corrected: rewritten to len/d0/sys_*) | 3 → 3 | sha 63c20f17d0f01077 before = after; full list PASS (6d3dd4f) |
| 1 | asm.rux | 22 → 0 raw calls (rewritten; 44 `as::op_*` names are Rux functions) | 8 → 8 | sha ecb4a8ee6690d84d before = after; full list PASS (c150958, fc0bc18) |
| 1 | cli.rux | 61 → 26 (rewritten 35; kept FfiCall 19, FfiBuf 15 need extern decls, ConstI64 1 changes bytes) | 5 → 5 | sha acc52341680348f6 unchanged; full list PASS (the data block was inside asm {}, fixed) |
| 1 | x64.rux | 18 → 1 raw call (`MaskAnd` at line 1306, kept on purpose; rest rewritten) | 8 → 8 | sha f4607270dfcff9b2 before = after; full list PASS (c45eda3, fc0bc18) |
| 1 | aarch64.rux | 18 → 0 raw calls (rewritten) | 2 → 2 | sha 2eb8634b09f0e9a4 before = after; full list PASS (c45eda3) |
| 1 | rux.rux | 20 → 0 raw calls (rewritten; 2 comment tokens remain) | 5 → 5 | sha cc0e8ecf3cc13fdf before = after; full list PASS (c45eda3, fc0bc18) |
