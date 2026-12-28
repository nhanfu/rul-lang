# Master plan: what is open, in one place

This document is the index for the open work. Each line points to the document that holds the detail. Nothing here is pushed to a remote unless the user says so.

Status words:
- DONE: on `develop` (head 195f9487), checked by its gate.
- BUILT: finished on a branch that is not merged yet. Now: the fixes of C1 to C5 on `claude/master-plan-issues` (section 7).
- RUNNING: an agent is working on it, in its own worktree.
- PLANNED: a document exists, no code.
- NOT STARTED: no document yet.
- DECISION FOR THE USER: the work waits for an answer; the options are in section 1.2.

One row can have two status words when its parts differ; the row then names the parts. The gate counts in section 3 are from a run on `develop` at 195f9487, with the paths of the new layout (`rux/`, `tools/`, `doc/`).

## 1. Index of open work

| Area | Document | Status | Next step |
|---|---|---|---|
| Repository layout: `selfhost/` renamed `rux/`; tools in `tools/`; documents in `doc/` | `doc/layout.md` | DONE on develop (fast-forward push of refactor-layout-2, 195f9487). The six path lines of the workflow `.github/workflows/selfhost.yml`: BUILT on `claude/master-plan-issues` (the push was accepted). The workflow still runs only for the branches `selfhost` and `selfhost-*` (doc/layout.md keeps those names) | merge the branch |
| Split of the long files | section 2 of this document; `doc/design/module-state.md` | DONE on `claude/master-plan-issues` (2026-12-27). Phase 0 failed (section 2.4); part files for whole files were built and DROPPED by the user (module-state.md, section 7). Accepted by the user and BUILT: region parameters (section 9, D-N23 to D-N33), the `data` of a module (section 11, D-N34 to D-N37), library functions of a module and parts of a module for a cycle (section 13, D-N38 to D-N46). All twelve files are split into modules (sections 10 and 12): tier2, wasm, aarch64, opt, tier0, link, decompile, x64, asm, vfy, cli and rux; `rux/lines_exceptions.txt` lists no file. Every tool gives the same output as before on its corpus | none |
| Review findings C1 to C5 of 9e8c2df8 | section 7 of this document | BUILT on branch `claude/master-plan-issues` (from develop db7227f5): all five fixed, each with a red test first; gates of section 3 run on the branch head (section 3.1) | the user reviews and merges the branch |
| Cost coverage (cases missing or weak) | `doc/design/cost-coverage.md`, sections 1 to 10 | DONE on develop | none |
| Cost minimum (`cost_min`), first phase: straight code, branches, calls, fixed loops | `doc/design/cost-coverage.md`, "Lower bounds and sorting"; `doc/design/cost-clauses.md` | DONE on develop (merged, 3f92defb; gate check_cost 11) | the rest of the lower bounds: the linear bound of `sort/ok_selection`, heap sort, bottom-up merge sort |
| Sorting examples | `examples/sort/`, `rux/check_sort.sh` | DONE (1b7caef9, 0b3b4efb) | none |
| Join example | `examples/join/nested.rux`, `rux/check_join.sh` | DONE (9007be98) | none |
| Error handling (SysResult) | `doc/design/error-handling.md` | P1 to P3 and `res_open_at` of P4: DONE on develop (merged, gates passed on 3b55f759: check_rux 691, check_proof 439). The rest of P4 (`res_read`, `res_write`), P5, P6, P7: PLANNED | the next phase of `error-handling.md` |
| Editor support (highlight and language server) | `doc/design/tooling-plan.md` | E0 to E2 (words, colours in VS Code, errors on save): DONE on develop (merged; gate check_editor 9). E3 to E7 (signature on hover, go to definition, completion, tree-sitter, formatter): PLANNED. Publishing: DECIDED by the user (U5), not before the licence is decided; the licence itself is open | E3 |
| Package manifest (`rux.toml`, `package.toml`), phase 1: package folder compiled with the program, caps checked | `doc/design/package-config.md` | DONE on develop (merged, 80494de1; gate check_package 11). Review findings C1 to C5: BUILT on `claude/master-plan-issues` (section 7) | merge the branch; then section 1.4, step 2 |
| Package manifest, phase 2 (artifact with hashes, `rux.lock`, checks of signed certificates; no registry) and phase 3 (process isolation, launcher, syscall filter) | `doc/design/package-config.md`, sections 0 and 2.3; `doc/design/package-plan-2-3.md` (to be written, section 1.4 step 2) | PLANNED: phase 2 and 3 are not started; the decisions of section 1.4 step 3 are needed first | write the plan document, then phase 2, then phase 3; registry last |
| Cross-checker in Python and Lean | `doc/design/crosskernel-and-cost.md`, `doc/design/crosskernel-lean.md` | DONE for phases P0 to P5 | none |
| Math library (min, max, ilog2, pow2) | `doc/design/math-library.md` | DONE (098ce04b, 58201ca6), with four open needs of the proof tools | see math-library.md, section "Needs of the proof tools, found here" |
| Kernel proof gaps (`!=` on integers in contracts) | `doc/design/rux-proof.md` | NOT STARTED; found in cost-coverage | a small red test first |
| Cost of data-dependent exits (T6) | `doc/design/cost-coverage.md`, "Lower bounds and sorting", item T6; section 1.1 of this document | NOT STARTED; its own item (decided by the user) | write its plan document |
| Crash-proof plan: prove the absence of the crashes that the program controls (division by zero, index, region size, call depth), and report the others (I/O, OS memory, power loss) with a clear exit code | `doc/design/crash-proof-plan.md` | IN PROGRESS: P0 done (`rux/tests/crash`, built through `rulc`); P1 done for code 72, `!=` guards and requires, code 74 and code 73 (`i64_sat`) (rux-proof.md D-P103 to D-P106); P3 done for Linux x86_64 executables (a stderr line for every trap); P3b Q1 (R7', errno names) and Q2 (`res_read`, `res_write`, `res_close`, `res_stat`, `res_fstat`) done (error-handling.md section 11) | decide 78 and `@bound` (a wrong bound still traps 70), P2 (`mem <N>`); then P3 for the other backends, P3b Q3 and on, P4 table |
| Memory allocator, the other plan | `doc/design/rux-allocator.md`, in the version on branch rux-allocator-zig017 (1 commit, aea395d3) | DECIDED by the user (U4, option b): kept unmerged as a reference. The `rux-allocator.md` of develop is a different plan: its phases 1 and 2 are DONE (3d84559e, fc2733ec), its phase 3 is not | take what is useful when phase 3 is planned, then drop the branch |
| N1. Intro site for Rux (GitHub Pages), with the wasm backend fixes it needs | `doc/design/rux-site.md` | PLANNED (2026-12-28). Found: the wasm backend refuses the image of `rux.rux` (SysStat, 0x76) and writes an invalid module for `asm.rux` and `vfy.rux` (wrong code section size) | decisions D-S1, D-S2; then W1, W4, P1 (section 8) |
| N2. Skill `rux-anything`: port a codebase to Rux piece by piece, with a gate at each step | `doc/design/rux-anything.md` | PLANNED (2026-12-28) | decisions D-A1, D-A2 (buffer parameters for `@c_export`); then B1 |
| N3. Compiler: speed, quality of generated code, no-crash proof of the compiler itself | `doc/design/compiler-perf-safety.md` | PLANNED (2026-12-28). Measured: front end 24.6 s on `rux.rux` (asm 0.55, vfy 0.22, x64 0.77); `x64` has no register allocation; `rulc` without `--allow-unverified` refuses `asm.rux` and `vfy.rux` | decision D-C1; then A1 to A6 and B1, B2 |
| N4. Rewrite open-source projects (pilot zlib, then sqlite, then well-known C/C++ libraries: xxHash, BLAKE3, zstd, simdjson, libpng, libjpeg-turbo, GEMM, FFT, RE2, ggml; peak-speed GPU kernels: CUTLASS-style GEMM, FlashAttention, Marlin) with rux-anything, several agents on the owner's Linux machine | `doc/design/rewrite-oss.md` (libraries in section 5) | PLANNED (2026-12-28). No agent started | after N2 B2 and N3 C2; decisions D-O1 to D-O5 |
| N5. Allocation errors as values, and `try` as in Zig (error propagation, no exceptions) | `doc/design/error-handling.md`, section 12 (phase Q9); `rux-allocator.md` D-A13 | PLANNED (2026-12-28). Found: `bytes::push` drops a byte without a word when the buffer is full; 24 of 56 `arena::push`/`copy` calls drop the result | decisions E10 to E15; then Q9a (`try`), Q9b (arena) |
| N6. Move parts of the Linux kernel to Rux one function at a time, the rux-anything way (not a rewrite) | `doc/design/linux-migrate.md` | PLANNED (2026-12-28), future plan only | after N2 and N4; L0 (choose a kernel version and check the candidates) can come at any time; decisions D-L1 to D-L6 |
| N7. One memory concept named `arena` (the keyword `region` and the v0.4 ISA arena become one), a column store `ArrowIPC` after Apache Arrow, vector lanes for every number type | `doc/design/arena-arrow-lanes.md` | PLANNED (2026-12-28), decided by the owner: rename everything to `arena`, add `ArrowIPC`, add lanes. `region` appears 24,438 times in 1,786 `.rux` files | the rename (R1 to R4) right after the waiting branches merge, alone; decisions D-R1 to D-R4, D-V1 to D-V4, D-A1, D-A2 |
| N8. GPU and other accelerators | `doc/design/gpu.md` (the plan lives there; this row only points to it) | PLANNED (2026-12-28). Placement in the `arena` declaration (`on gpu`, `on workgroup`), explicit copies, WGSL through wgpu first, a CPU simulator first; then a backend per accelerator on one shared middle layer: SPIR-V (Vulkan), PTX (CUDA), MSL (Metal), StableHLO (TPU), AMDGCN (gpu.md section 9); accelerator number types `bf16`, `fp8`, `i4`, `tf32` mode and mixed-precision `mma` (gpu.md section 10); matrix opcodes in the `.rl` ISA, tile level and array level, profile `minor = 2` (gpu.md section 11) | after N7 V1 (`f32`) and N5 Q9a (`try`); decisions D-G1 to D-G7 |

## 1.4 Order of the open work

Decided by the assistant, to be confirmed by the user at each step. Each step ends with its gates.

1. **Fix the review findings of the package phase 1, C1 and C2.** Red test first (C1: a file inside a package folder used as a module by another name; C2: the language server reports a wrong error on a valid package file). Then C3 to C5 (small). BUILT on `claude/master-plan-issues`, waiting for the user's review (section 7).
2. **Write the plan document for phase 2 and phase 3** (`doc/design/package-plan-2-3.md`). Documents only, no code. It holds the answers of section 1.4 step 3 as recommendations until the user accepts or changes them.
3. **Decisions of the package design: DECIDED by the user on 2026-12-27, all six as recommended** (recorded in `package-config.md`, section 5):
   - a dependency without a `[permissions]` table is an error, not a warning;
   - versions are exact, no ranges;
   - `rux.lock` is required when a dependency has a version, and optional for a `path` dependency;
   - no registry yet: only `path` and local artifacts;
   - the manifest is part of the source and changes to permissions are reviewed like any other change; a build never raises a permission;
   - the flag `unsafe-inprocess` is forbidden in the first version.
4. **Phase 2:** artifact with hashes, `rux.lock`, checks of signed certificates; local packages only.
5. **Phase 3:** process isolation, launcher, syscall filter, network limit by proxy.
6. **Registry:** last, with its own design of download, verification and signing.

Also in this order, before the package work resumes:
- restore the workflow `selfhost.yml` (six path lines): BUILT on `claude/master-plan-issues`;
- the split of the twelve long files (section 2.4): DECIDED, (b) an exception for the twelve files now (BUILT: `rux/check_lines.sh`, `rux/lines_exceptions.txt`), and a design for (a), a way to share state (PLANNED: `doc/design/module-state.md`);
- U5 and U6: DECIDED by the user, the extension is not published until its licence is decided; the gate with an exception list is BUILT (`rux/check_lines.sh`);
- the revert of `41253e52` in `rux/proof/oblig.rux`: DROPPED by the user's decision U7 (section 1.2).

## 1.1 Data-dependent cost (T6, not started)

Not covered by the fixed-loop phase of `cost_min`. Covers:
- loops with `break`, `return` or a second condition: each exit needs its own obligation (the counter is at least E at that exit);
- lower bounds that depend on the data (for example insertion sort on sorted input, binary search at its best);
- cost by a data quantity (for example the number of inversions k), with a ghost variable in the loop body;
- the tight worst case, with a named input and its counted steps.

Not covered by T6: recursion with two calls (refused today), and the lower bound of a class of algorithms (a separate Lean development).
Cases that wait for T6: insertion with early stop, binary search, heap sort (sift-down), and the data-dependent part of the sorting table.
Next step: a plan document of its own, written by an agent, after the fixed-loop phase is merged.

## 1.2 Decisions for the user

| Nr | Question | Options | Recommendation |
|---|---|---|---|
| U1 | Is the direction of the package design approved? Evidence: commit 615ce43a says "proposed for the user to approve". The brief of phase 1 (`package1.txt`, outside the repository) lists rules of phase 1 as "Decisions already taken by the user". The approval itself is only in the conversation; no file or commit of the repository records it | (a) confirm section 0 of package-config.md as the direction, sections 1 to 5 stay a draft; (b) approve the whole document; (c) not approved, package-phase1 is not merged | DECIDED by the user: (a). Phase 1 tests section 0 only; sections 1 to 5 still have open points (package-config.md, sections 5 and 6) |
| U2 | Name of the program manifest | (a) `rux.toml`; (b) `rul.toml` | DECIDED by the user: (a). Branch package-phase1 reads `rux.toml`. `rul new` already writes a `rul.toml` for Rul projects, with a `[project]` table and other keys (`rux/cli.rux`), so one name would stand for two formats. Look at the reason in the report of phase 1 before confirming |
| U3 | Line limit for new files in `rux/proof/`: does Q5 (`crosskernel-and-cost.md`, 1500 lines) stay, now that `.rux` files have 2000? | (a) Q5 stays for `rux/proof/`; (b) 2000 replaces it | DECIDED by the user: (a). The proof kernel is trusted code, and no file is in the way: `cost.rux` has 1026 lines, `laws.rux` 68. `oblig.rux` keeps its cap of 4000 in both cases |
| U4 | Branch rux-allocator-zig017: keep or drop? It starts at 1e49849e, before the phases 1 and 2 of the allocator, and rewrites the whole plan with Zig 0.17.1 as the reference. A merge conflicts in rux-allocator.md | (a) drop the branch; (b) keep it unmerged as a reference; (c) bring parts of it into rux-allocator.md as a new proposal | DECIDED by the user: (b) until phase 3 of the allocator is planned, then take what is useful and drop it. Do not merge it as it is: it says that no code exists |
| U5 | Licence and publishing of the editor extension | tooling-plan.md, section 8 | DECIDED by the user on 2026-12-27: not published until the licence is decided. The licence itself is still open (tooling-plan.md, T8) |
| U6 | Should a gate enforce the limit of 2000 lines once the split is done? | (a) yes, with the exceptions written down; (b) no | DECIDED by the user on 2026-12-27: (a). BUILT: `rux/check_lines.sh` (2000 per `.rux` file, 1500 for a new file of `rux/proof/` by U3, 4000 for `oblig.rux`), the twelve files in `rux/lines_exceptions.txt`, rule tests `rux/tests/lines/run.sh` |
| U7 | Revert commit `41253e52` (the header comment of `rux/proof/oblig.rux` names `rux/` instead of `selfhost/`)? The reason for the revert is not written in the repository | (a) keep the comment as it is and drop the item; (b) revert, so that the trusted kernel has no change from the rename | DECIDED by the user on 2026-12-27: (a). The comment stays, the item is dropped |

The questions about the manifest itself are in package-config.md, section 5.

## 1.3 Merges and state

- error-result, cost-min, tooling-impl and package-phase1 were merged into `rux-primitives` (merge commits b616ab80, 3f92defb, 7c116530, 80494de1). The only conflict was in `rux/rux.rux`: two groups of memory slots; the cost group now follows the SysResult group and `OB_TOT` = 10679498. The editor words were added in ac12a833 and 9e8c2df8.
- That head was pushed to `develop` (9e8c2df8). Then the branch refactor-layout-2 (the rename and the moves of section 1) was pushed to `develop` as a fast-forward (195f9487). It was first pushed as its own branch for review.
- Every gate of section 3 was run on 195f9487 with the new paths: all pass with the counts in section 3.
- The workflow `.github/workflows/selfhost.yml` named the old path; fixed on `claude/master-plan-issues` (section 1, first row). The local branch `refactor-layout` (an earlier rename attempt, never pushed) can be deleted; it is not needed. The branch `rux-allocator-zig017` is kept as a reference.

## 2. Long files (planned)

Measured on develop at 195f9487, lines of the tracked source files, without `tools/lean/` and without Markdown:

| Lines | File | Note |
|---|---|---|
| 36,886 | rux/rux.rux | compiler |
| 15,051 | rux/cli.rux | command-line interface |
| 11,509 | rux/vfy.rux | verifier |
| 8,475 | rux/asm.rux | assembler |
| 7,996 | rux/x64.rux | x86-64 backend |
| 4,896 | rux/tools/decompile/decompile.rux | tool |
| 4,410 | rux/tools/link/link.rux | tool |
| 4,176 | rux/tier0/tier0.rux | tier 0 backend |
| 3,994 | rux/opt/opt.rux | optimiser |
| 3,950 | rux/proof/oblig.rux | proof kernel, cap 4000 |
| 3,496 | rux/tier2/tier2.rux | tier 2 backend |
| 3,095 | rux/wasm/wasm.rux | WebAssembly backend |
| 2,969 | rux/aarch64.rux | ARM backend |
| 2,128 | rux/rt/sys.S | runtime, assembly |
| 1,590 | packages/http/http.rux | package |

Limit decided by the user: 2000 lines per `.rux` file. `.rul` files of `rul-lang` keep their own limit of 5000. Files over 2000 lines: rux.rux, cli.rux, vfy.rux, asm.rux, x64.rux, decompile.rux, link.rux, tier0.rux, opt.rux, tier2.rux, wasm.rux, aarch64.rux.

Not part of the split:
- `rux/proof/oblig.rux` (3950) has its own cap of 4000 lines and must not grow beyond it.
- `packages/http/http.rux` (1590) is within the limit.
- `rux/rt/sys.S` (2128) is assembly, so the limit does not apply.

New files in `rux/proof/`: whether the 1500 lines of decision Q5 (`crosskernel-and-cost.md`) stay is question U3 of section 1.2.

### 2.1 What the split must keep

- Every expected output stays byte for byte: the bootstrap check (stage 2 equal to stage 3), the golden outputs, and every gate count in section 3.
- The obligations and the trust table of the proof kernel must not change when a file is split (a split changes the layout of the sources, not the rules).
- The module system (rux-modules.md) already gives one qualifier per file, and the bootstrap already compiles with small `use` modules: `rux.rux` uses `zig.ascii`, `asm.rux` uses `zig.ascii` and `zig.bits`, `proof/oblig.rux` uses `proof.laws` and `proof.cost`.
- NOT verified: a split of code that shares regions or `data`. The regions of a module are private (D-N7), and a module may not hold `cap`, `export` or `data` (D-N10). Each of the twelve files has one `data` block, one `cap` line and between 7 and 21 regions (counted with grep at bbc0a2e3). It is the first question of the plan.

### 2.2 Phases (to be run later, one file per phase)

Phase 0, a check first: can a part of a compiler file that shares regions or `data` with the rest become a module? Red test: a two-file split of one small part of that kind, for example a few functions that read and write the same region as the rest of the file, with the bootstrap equal. A split of functions without shared state is no test, as that works today. Stop if it cannot be done.

Phases 1 to 12, one file each, in order of size, smallest first (decided by the user):

| Phase | File | Lines |
|---|---|---|
| 1 | `rux/aarch64.rux` | 2969 |
| 2 | `rux/wasm/wasm.rux` | 3095 |
| 3 | `rux/tier2/tier2.rux` | 3496 |
| 4 | `rux/opt/opt.rux` | 3994 |
| 5 | `rux/tier0/tier0.rux` | 4176 |
| 6 | `rux/tools/link/link.rux` | 4410 |
| 7 | `rux/tools/decompile/decompile.rux` | 4896 |
| 8 | `rux/x64.rux` | 7996 |
| 9 | `rux/asm.rux` | 8475 |
| 10 | `rux/vfy.rux` | 11509 |
| 11 | `rux/cli.rux` | 15051 |
| 12 | `rux/rux.rux`, last: the bootstrap depends on it most | 34912 |

Each phase has two commits: first the red test (a check that fails while the file is over 2000 lines), then the split. After the split, the full gate list of section 3 with its second table. A phase that changes a golden output stops and reports it.

### 2.3 Decisions

1. Limit for `.rux`: DECIDED by the user, 2000 lines.
2. Order: DECIDED by the user, from smallest to largest, as listed in 2.2.
3. A gate for the limit: DECIDED (U6), `rux/check_lines.sh`, with the exceptions in `rux/lines_exceptions.txt`.

### 2.4 Result of phase 0: a part that shares state cannot become a module

Run on 2026-12-27 on copies of `rux/aarch64.rux`, with the compiler of this branch. The part taken out was the SHA-256 code (`cg::sha_init`, `sha_k`, `sha_rotr`, `sha_be32`):
it shares the regions `r_got` and `r_out` with the rest of the file and reads constants of the `data` block.

| Arrangement | Result |
|---|---|
| the module uses the program's regions | `undefined name `r_got`` |
| the module has its own `data` block | `a module holds only use DIRECTORY.FILE, const, region, ..., not: `data`` |
| the module declares the regions it needs and reads the program's `data` block `d0` | `only a region can be indexed` |
| the same, with the reads of `d0` replaced by zero, the program keeps its own declarations | the string constant of a `data` item is unknown in the module (`unknown node symbol or immediate 'm1_K_SHA_K_off'`) |
| the same, the program's declarations of the two regions removed | `undefined name `r_out`` in the program: the regions of a module are private |
| a region as a parameter of a function (`u8[]`, `region u8`, `[]u8`, `*u8` were tried) | `expected `slot``: there is no such parameter |

This follows from D-N5, D-N7, D-N8 and D-N10 of rux-modules.md. All twelve files of section 2.2 have regions and a `data` block shared by their functions, so phases 1 to 12 were not started.
A split of functions without shared state works, but the plan does not count it as a test. One other way exists and was not taken, because it is not a split: move the state into one module
and replace every access by a function call. It changes the code of the compiler, and a module cannot choose the slot numbers that `input` and output regions need (D-N8).

Decided by the user on 2026-12-27: the twelve files are exceptions of the gate `rux/check_lines.sh` (`rux/lines_exceptions.txt`). Part files (`doc/design/module-state.md`) were built and then dropped by the user the same day; the independent pieces of the files become real modules instead, one at a time (module-state.md, section 7). The first is `rux/softf64.rux`.

## 3. Gate list (for every phase in this document)

bootstrap stage 2 equal to stage 3 (asm 391171, vfy 520294, x64 335729 bytes); check_rux 691; check_proof 439; check_cost 11; check_modules 54; check_employee 20; check_employee_rules 59 (run with bash); check_summary 1052 same, 17 refused, 0 different, 140 unsupported; check_jumps 93; check_join 4; check_sort 13; math check_math 3, drift 17; check_crosskernel 5; check_oblig_format 21; check_package 11; check_editor 9; check_lines (no file over its limit, twelve exceptions); check_lean 3 with 31 theorems and only the axioms Classical.choice, Quot.sound, propext.

These are the counts on develop at 195f9487 (the new paths); they were all run on that commit.

### 3.1 Run on branch `claude/master-plan-issues` (2026-12-27)

Same counts as above for: bootstrap (same sizes, stage 2 equal to stage 3), check_rux 691, check_proof 439, check_cost 11, check_modules 54, check_employee 20, check_employee_rules 59, check_summary (1052, 17, 0, 140), check_jumps 93, check_join 4, check_sort 13, math drift 17, check_crosskernel 5, check_oblig_format 21. check_package 11 parts (use_unknown has 8 cases, manifest 18). check_editor: words 9, tokens 4, scopes 9, vscode 10, diagnostics 29.
Not run there, for want of a tool in that environment, and not touched by the branch (no change in `tools/lean/`, `rux/proof/` or the kernel): check_lean, the Lean part of check_math, check_arena and check_arena_grow (both need `lake`), the `extension` part of check_editor (needs the VS Code binary).
Second table: check_rux_comments ok; check_vfy 27 same; check_x64 291 same; check_cli 115 same, 15 unsupported; check_m7 pass; tests/shared/run.sh pass; check_asm 0/0 (the same on develop); check_aarch64 PENDING-CI on x86_64; check_wasm 50 same; check_tier0 pass; check_tier2 45 same; check_opt 225 same with 2 rejected by the verifier, `r05_bounds` and `w2_oob` (the same on develop db7227f5); check_tools decompile 220 same; check_rulc_src 20; check_depth 27; check_oblig_cache 12.

New gate since then: check_lines (U6), with its rule tests `rux/tests/lines/run.sh` (7).

Run again after `rux/softf64.rux` (module-state.md, section 7): the same counts, except check_rux 692 (the module's test `mod_softf64`) and the two summary lines of tier2 in `rux/golden/check/summary.txt` (7578 nodes, from 7515). check_tier0 30, check_tier0_f64 20, check_tier2 45, check_cli 115 and check_bench 83 give the same results with the module.

Gates for the files of section 2.2. They are needed for every phase of the split, and for any other change to these files:

| Gate | Covers | Last known result |
|---|---|---|
| check_modules | `use` and modules | 54, `errors2.out` and `tooling.out` |
| check_rux_comments | the comment lines of the ported sources | passed, `errors2.out` and `tooling.out` |
| check_vfy | vfy.rux | C.3 |
| check_x64 | x64.rux | C.3 |
| check_cli | cli.rux | C.3 |
| check_m7 | shared libraries | C.3 |
| tests/shared/run.sh | shared libraries | C.3 |
| check_asm | asm.rux | no count found |
| check_aarch64 | aarch64.rux | no count found |
| wasm/check_wasm | wasm.rux | C.3 |
| tier0/check_tier0 | tier0.rux | C.3 |
| tier2/check_tier2 | tier2.rux | no count found |
| opt/check_opt | opt.rux | no count found |
| `tools/check_tools.sh decompile` | decompile.rux; without the argument the script leaves it out | no count found |
| check_rulc_src | the compiler sources through rulc, link.rux and decompile.rux too | C.3 |
| check_depth, and the `.link` tests of check_rux | link.rux, by `rul link` on a few programs. No gate made only for link.rux was found; phase 6 needs one | no count found for check_depth |
| check_arena, check_arena_grow | the arena | C.3 |
| check_oblig_cache | the cache of proof results | C.3 |

C.3 is the table "Counts that must not change" in `crosskernel-and-cost.md`. Its numbers are from an earlier head, and these gates were not run for this document. Before phase 0, run every gate of this table once on the head of that day, and write the counts here.

## 4. What this document does not cover

Items in the other documents are not repeated here; this file only points to them. Where a status here and a status in another document differ, the other document is right and this one must be corrected. Work on a branch that is not on `develop` is described by the document on that branch, not by its copy on `develop`.

## 6. Decisions taken by the user

After the fix report of the master plan review:

- The existing packages (`packages/http`, `tls`, `sqlite`, `ws_frame`) stay as linked units. Conversion waits for the phase 2 and 3 design (package-config.md, section 0). Recommended by the assistant and accepted.
- The growth of `rux/rux.rux` from the package phase 1 (about 1,225 lines, now 36,137) is accepted for now. A refactor plan for the compiler is to be made later, and run last, after the other work in this document. The plan now exists (2026-12-28, item N3, `compiler-perf-safety.md`); its decision D-C1 asks whether its measuring and proof parts may come first.

## 7. Open issues from the code review of 9e8c2df8

All five are fixed on branch `claude/master-plan-issues` (not merged). Each fix has a commit with its red test before it.

- C1: FIXED. `rux/rux.rux`, `rx::pk_pathdep`: a module file `DIR/FILE.rux` found in the folder of the program is refused when DIR is the path of a dependency (a path has no `.`, `..` or empty part, and DIR is one name, so that is the only way the file lies in the folder of a package). The open decision was taken as recommended: a package may not use a module of its own folder either. Tests: `rux/tests/package/use_unknown/in_dep_folder`, `from_program`, `own_folder`.
- C2: FIXED. `tools/editors/lsp/checks.py`: a file NAME.rux beside a package.toml with the name NAME is checked with `rux --package`, its modules found from the folder of the `rux.toml` above it (or the folder above the package's folder when there is none). Tests: two cases in `tools/editors/tests/test_diagnostics.py`.
- C3: FIXED, stricter than the finding, and kept strict by the user's decision of 2026-12-27. `rx::pk_islink`: each part of the path of a package and each file read in it (package.toml, NAME.rux) is checked with `lstat`; a symbolic link is refused, also one that stays inside the project, since the target is not read. Tests: `rux/tests/package/manifest/path_link`, `file_link`.
- C4: FIXED. A `rux.toml` that `open` does not find but `lstat` does (a link to no file) is refused. Test: `rux/tests/package/manifest/dangling_link`.
- C5: FIXED. `tools/editors/gen.py --check` names a `K_PK_` word list that `words.json` does not list (`manifest_lists`), and refuses a `K_PK_CAPS` that is not the capability group without NONE, in its order (the bit of a capability in a manifest is its place in `K_PK_CAPS`, as in `rx::capval`). Tests: three cases in `tools/editors/tests/test_words.py`.

The findings as reported:

- C1 (important): a file inside a package's folder can be used as a module by a name that is not the package's name. Reproduced: a package `greet` with path `pk/greet` uses `lib.extra` (a file under a different package's path) and calls a hidden function. Fix: when a module file is found, refuse it if it lies inside the path of any dependency. Open decision: may a package use a module in its own folder (recommendation: no).
- C2 (important): the editor language server reports a wrong error on a valid package file (a file with `cap`, `export fn` or `extern` is classed as a linked file in `tools/editors/lsp/checks.py`, functions `kind_of` and `link`). check_editor does not catch it. Fix: with `package.toml` beside the file, check it with `--package` and find modules from the folder with `rux.toml`.
- C3 (nit): a path that is a symbolic link may point outside the project (`package-config.md` states this as a known limit).
- C4 (nit): a dangling `rux.toml` symbolic link is treated as no manifest; the spec says a manifest is never ignored silently.
- C5 (nit): the editor words file does not check the table of capability words (`K_PK_CAPS` and the other `K_PK` tables) against the capability group.

## 8. New items N1 to N8 (2026-12-28)

Asked by the owner on 2026-12-28. Planning only: each item has its own document; nothing is built. Measured on `develop` at `2b9af35` in a Linux container (4 CPUs, node 22, no `perf`).

### 8.1 Suggested order

0. **N7 R1 to R4 (rename `region` to `arena`, the string library to `TextPool`).** One agent, alone, right after the waiting branches merge: it touches almost every file, so every later branch starts from the new names.
1. **N3 A (measure) and N3 B1, B2 (count the unproved obligations of every compiler tool).** They change no generated code, and N1, N2 and N4 all need their numbers. This moves part of the "compiler refactor" that section 6 put last; decision D-C1.
2. **N5 Q9a and Q9b (`try`, arena results).** Small and local to `rux` and `stdlib/rux/arena.rux`; it finishes E9 and the gap of D-A13 (a full arena that nobody checks). Q9c (`bytes`, 804 calls) after Q9b, with `rul rewrite`.
3. **N1 W1, W2, W4 (wasm: large modules, SysStat, browser host), then N1 P1 (site skeleton with demos built ahead of time).** Publishing (N1 P4) waits for the owner's yes, as every public post does.
4. **N2 B1, then B2 (buffer parameters for `@c_export`, a language change), then B3 (pilot on zlib).**
5. **N3 C1 (front end hot spots), C2 (register allocation in `x64`).**
6. **N4 O1 to O5 (zlib pilot with one agent, then sqlite with several agents).** After N3 C2, because before it the numbers mostly show the missing register allocation.
7. **N6 L1 to L5 (Linux kernel functions, one at a time: CRC first, then lz4 or zlib from N4).** Needs a freestanding mode, buffer parameters (D-A2), relocatable `.o` output and the kernel's calling rules; a no-OS backend only when a chosen piece needs it. L0 (reading and choosing) can come at any time.

Existing items keep their place: the decision on code 78 and `@bound` (crash-proof plan), P2 (`mem <N>`), the package phases 2 and 3. N5 does not depend on them. N3 B3 overlaps with crash-proof P4 (the table of what is proved) and should be done together.

### 8.2 Decisions for the owner

| Nr | Question | Recommendation | Document |
|---|---|---|---|
| D-C1 | Do the measuring (N3 A) and the compiler's own proof (N3 B) now, before the rest of the refactor? | yes; the speed work (N3 C) after the items now open | compiler-perf-safety.md, 7 |
| D-S1 | Where the site lives | GitHub Pages of `nhanfu/rul-lang` first; `rul-lang.org` keeps the old Rul page until the new one is ready | rux-site.md, 6 |
| D-S2 | Playground in the browser | first version: demos built ahead of time (as blood-lang.org); compile in the browser after W7 | rux-site.md, 6 |
| D-A1, D-A2 | First source language of rux-anything; buffer parameters for `@c_export` | C; yes, add buffer parameters (sqlite cannot be ported one function at a time without them) | rux-anything.md, 6 |
| E10 to E15 | `try` syntax, error codes or error sets, one result type, `errdefer`, proved-fit forms, `try` in `main` | `try f(..)`; negative codes, the possible errors stated as an `ensures`; reuse `SysResult`; no `errdefer` yet (a live linear value at a `try` is refused); add `push_fit` forms; no `try` in `main` | error-handling.md, 12.4 |
| D-C2 to D-C5 | golden bytes of `x64` change with register allocation; threshold for "optimized"; machine for numbers; an input too large for the compiler | accept, gates compare behaviour plus fuzz between Tier 0 and native; 1.5x C at the median, 2x per opcode; the owner's Linux machine; an error and exit 1 | compiler-perf-safety.md, 7 |
| D-O1 to D-O5 | pilot, machine and agent count, scope in sqlite, timing, where ported code lives | zlib; half the cores for agents and 2 for measuring; hot units first; after N3 C2; a separate repository per target project | rewrite-oss.md, 5 |
| D-O7 | peak-speed GPU target | kernels (CUTLASS GEMM, FlashAttention, Marlin) rather than whole serving engines (vLLM, TensorRT-LLM, SGLang), which are mostly Python and batch scheduling around those kernels | rewrite-oss.md, 5 |
| D-O6 | which C/C++ libraries after sqlite | xxHash and BLAKE3 first, then zstd, simdjson, libpng and libjpeg-turbo, GEMM, FFT, RE2, ggml (needs the GPU backends) | rewrite-oss.md, 5 and 6 |
| D-L1 to D-L6 | first kernel piece, module or static link, kernel version, licence of ported code, upstream, atomics and interrupts | CRC; a `.ko` module first; one LTS version pinned; GPL-2.0 for ported code in a separate repository; experiment only, no upstream for now; design atomics and interrupts only when a piece needs them | linux-migrate.md, 7 |
| D-R1 to D-R4, D-V1 to D-V4, D-A1, D-A2 | name of the string library; when `region` becomes an error; opcode names in `.rul`; the old v0.4 arena opcodes; vector width; integer overflow on narrow lanes; first lane types; `f16`; scope and name of `ArrowIPC` | `TextPool<T>`; right after the rename; `Arena*` names, same opcode numbers; keep reading old images; fixed 64-byte vectors; proved no overflow plus explicit `wrapping_`/`sat_` operations; `i64`, `i32`, `f32` first; `f16` as storage first; version 1 as in the document, module `arrow` | arena-arrow-lanes.md, 6 |
| D-G1 to D-G12 | GPU: where memory lives, copies, sums on the GPU, first host, the owner's GPU, CUDA, keywords | `on gpu` in the `arena` declaration; explicit copies; sums by workgroup tree within a tolerance, the CPU order on request; wgpu-native on Linux first; tell which GPU the machine has; backends after WGSL in the order SPIR-V, PTX, MSL, StableHLO, AMDGCN; the owner's hardware first, each cloud rental (NVIDIA, TPU) approved by the owner; `on gpu`, `on workgroup`, `gpu kernel fn`; add `bf16`, `fp8`, `i4` storage, `tf32` mode and mixed-precision `mma`, lossy conversions always explicit; a small set of matrix opcodes (tile and array levels), not a BLAS in the ISA, with a fixed list of tile shapes | gpu.md, 12 |

## 9. Roadmap: what runs in sequence, what runs in parallel, and where to use several agents (2026-12-28)

Asked by the owner on 2026-12-28. It covers N1 to N6, the Zig oracle port that is running now (branch `claude/zig-oracle-port`, head `16cc660b`), and the items that were already open (code 78 and `@bound`, `mem <N>`, the test extensions X1 to X4, error phases Q3 to Q5, T6, the editor E3 to E7, the package phases 2 and 3). Nothing here starts before the owner has reviewed the plan and the waiting branches are merged.

### 9.1 Why some work cannot run side by side

Two agents can work at the same time only when they change different files, or when one of them only reads. In this repository a few places are shared by many items, so the items that touch them form a queue with one agent at a time:

| Shared place | Files | Items that change it | Rule |
|---|---|---|---|
| Everything (rename) | almost every file: `.rux`, `.rul`, `.md`, `rux/oracle/zig`, `tools/editors`, golden | N7 R1 to R4 | **stop the world**: one agent, no other branch open while it merges; a branch still open afterwards runs `rul rewrite --arena` before it rebases |
| ISA and verifier | `doc/rul_spec_v1.md`, `doc/rul_isa_card_v1.md`, `rux/vfy.rux`, `rux/vf/`, `rux/tier0/` | N7 V0, V1 (new lanes, profile `minor = 2`) | one agent at a time; after V1 each backend adds the lanes on its own |
| Front end and language | `rux/rux.rux`, `rux/rx/*.rux` (parser, lowering, obligations `ob*.rux`) | N7 V1 (lane types in `kernel fn`), N5 Q9a (`try`), code 78 and `@bound`, P2 `mem <N>`, X2 (`cap(...)` on functions), Q3 to Q5 (`res_*` calls), N2 B2 (buffer parameters), N3 C1 (front end speed), N6 L1 (freestanding mode) | **one agent at a time** (the front end queue); each change merges before the next starts |
| Seed of the front end | `rux/seed-rux/` | any change that makes the compiler's own sources use new syntax (`try` in `rux/*.rux`, Q9b) | only the agent whose change needs it refreshes the seed, at the end of its step |
| Zig oracle of the front end | `rux/oracle/zig/` (from the port, adds files only) | every language change above, once the oracle is merged | the language change and its oracle update are one step of the same agent |
| x64 backend | `rux/x64.rux`, `rux/x6/*.rux` | N3 A2 (node map, small), N3 B3 for x64, N3 C2 (register allocation, large), N7 V2 (new lanes, after C2), N2 B2 (buffer ABI), N6 L1 (`.o` output, kernel rules) | **one agent at a time** (the backend queue); C2 is one agent, not split |
| Proof kernel | `rux/proof/oblig.rux` (cap 4000 lines), `tools/lean` | T6, the proof part of 78 and `@bound`, N3 B4 (kernel capacity) | one agent at a time; trusted code |
| Golden outputs | `rux/golden/*` | N3 C2 (x64 bytes change, D-C2), W1 to W6 | one owner per golden folder |
| Measuring | the machine's CPU | N3 A, N4, N6, N1 benchmarks | correctness gates run side by side; speed runs one at a time under a lock (`rewrite-oss.md`, section 3) |

Files that only one item touches can be worked on side by side: `rux/wasm/` (N1 W), `site/` (N1), `.agents/skills/rux-anything/` (N2), `tools/perf/` (N3 A), `stdlib/rux/arena.rux` and `stdlib/zig/` (N5 Q9b, Q9c), `tools/editors/` (E3 to E7), `stdlib/arrow/` (N7 A1, A2, after the rename), and the separate repositories of N4 and N6.

### 9.2 Activity diagram

Arrows are order. A fork (`⟨fork⟩`) means the lanes under it run at the same time; a join (`⟨join⟩`) waits for all of them. Orange boxes are the front end queue and the backend queue (one agent at a time); green boxes are split across several agents (the count is in the box); grey boxes are decisions or acts of the owner.

```mermaid
flowchart TD
  classDef owner fill:#e5e7eb,stroke:#6b7280,color:#111
  classDef queue fill:#fde68a,stroke:#b45309,color:#111
  classDef multi fill:#bbf7d0,stroke:#15803d,color:#111
  classDef fork fill:#111,stroke:#111,color:#fff

  Z["Zig oracle port, running<br/>rux/oracle only"] --> R0
  M["master-plan-issues and this plan<br/>waiting for review"] --> R0
  R0["Owner reviews, merges, answers D-C1, E10-E15, D-S1, D-R1"]:::owner --> REN
  REN["N7 R1 to R4: region becomes arena, the string library Arena of T becomes TextPool<br/>1 agent, stop the world"]:::queue --> F1

  F1(["⟨fork⟩ wave 1"]):::fork

  subgraph lane_fe["Front end queue: 1 agent at a time"]
    FE1["N5 Q9a: try"]:::queue --> FE2["78 and @bound, P2 mem"]:::queue --> FE3["X2: cap on functions"]:::queue
  end
  subgraph lane_proof["Compiler proof"]
    P1["N3 B1, B2: rulc --report-all, table"] --> P3["N3 B3: fix obligations<br/>x4 agents, one per tool"]:::multi --> P4["N3 B4: rux.rux, kernel capacity"]
  end
  subgraph lane_measure["Measuring"]
    MA["N3 A1, A5, A6: timing, benchmarks, profile"] --> MB["N3 A2 to A4: node map, rul prof, per opcode<br/>backend queue, small"]:::queue
  end
  subgraph lane_wasm["Wasm and site"]
    W1["N1 W1, W2, W3, W5: rux/wasm"] --> SP1["N1 P1: site skeleton, demos built ahead"]
    W4["N1 W4: browser host"] --> SP1
  end
  subgraph lane_other["Independent"]
    S0["N2 B0: read rust-anything, skill skeleton"]
    T1["X1 Gen and X3 Io.sim<br/>x2 agents: driver, stdlib"]:::multi
    L0["N6 L0: pick a kernel, check candidates, read only"]
    V0["N7 V0: ISA design, minor = 2: lanes, accelerator types, matrix opcodes"]
    AR["N7 A1, A2: ArrowIPC layout and IPC read and write<br/>x2 agents"]:::multi
    ED["Editor E3 to E7"]
  end

  F1 --> FE1
  F1 --> P1
  F1 --> MA
  F1 --> W1
  F1 --> W4
  F1 --> S0
  F1 --> T1
  F1 --> L0
  F1 --> ED
  F1 --> V0
  F1 --> AR
  FE3 --> J1
  P4 --> J1
  MB --> J1
  SP1 --> J1
  S0 --> J1
  T1 --> J1
  L0 --> J1
  ED --> J1
  V0 --> J1
  AR --> J1
  J1(["⟨join⟩ then ⟨fork⟩ wave 2"]):::fork


  subgraph lane_fe2["Front end queue"]
    FE4["N3 C1: front end hot spots"]:::queue --> V1["N7 V1: lanes i64, i32, f32 in Tier 0, vfy, front end"]:::queue --> FE5["N2 B2: buffer parameters<br/>front end, then backend queue"]:::queue --> FE6["Q3 to Q5: res_ socket and channel calls"]:::queue
  end
  subgraph lane_be["Backend queue"]
    C2["N3 C2: register allocation in x64<br/>1 agent, not split"]:::queue --> V2["N7 V2: new lanes in x64"]:::queue --> C4["N3 C4 with N7 V3: aarch64 and wasm, registers and lanes<br/>x2 agents, one per backend"]:::multi
  end
  subgraph lane_stdlib["Library"]
    Q9b["N5 Q9b: TextPool returns SysResult"] --> Q9c["N5 Q9c: bytes and deque, by rul rewrite<br/>x3 agents, split by folder"]:::multi
  end
  subgraph lane_skill["Skill"]
    B1["N2 B1: bridges, record, diff, gate"]
  end
  subgraph lane_gpu["GPU, gpu.md"]
    G01["N8 G0, G1: shared struct layout, Gpu capability, CPU simulator<br/>x2 agents"]:::multi
  end
  subgraph lane_arrow["ArrowIPC"]
    A3["N7 A3: round trip with pyarrow, Arrow test files, fuzz"]
  end
  subgraph lane_site2["Site"]
    W6["N1 W6 with X4: channels on wasm, deterministic scheduler"] --> SP3["N1 P2, P3: f64 demo, benchmarks"]
    SP3 --> PUB["N1 P4: publish"]:::owner
  end

  J1 --> FE4
  J1 --> C2
  J1 --> Q9b
  J1 --> B1
  J1 --> W6
  J1 --> A3
  J1 --> G01
  FE5 --> B3
  B1 --> B3
  C2 --> J2
  C4 --> J2
  FE6 --> J2
  Q9c --> J2
  B3["N2 B3 = N4 O1: zlib pilot, 1 agent"] --> J2
  PUB --> J2
  A3 --> J2
  G01 --> J2
  J2(["⟨join⟩ then ⟨fork⟩ wave 3"]):::fork


  subgraph lane_n4["N4 sqlite"]
    O2["O2: spawn and status scripts, lock for measuring<br/>test with x2 agents"]:::multi --> O3["O3: profile speedtest1, list units<br/>1 coordinating agent"] --> O4["O4: port units<br/>N agents, about half the cores, one unit each"]:::multi --> O5["O5: report"] --> O6["Libraries: xxHash, BLAKE3, zstd, simdjson, libpng, libjpeg-turbo, GEMM, FFT, RE2, ggml, CUTLASS GEMM, FlashAttention<br/>one repository and several agents each"]:::multi
  end
  subgraph lane_n6["N6 Linux"]
    L1["L1: freestanding, .o output, kernel rules<br/>front end and backend queues"]:::queue --> L2["L2: CRC"] --> L3["L3: xxhash, lz4, zlib<br/>x3 agents, one per library"]:::multi --> L4["L4: sort, bitmap"] --> L5["L5: review"]
  end
  J2 --> O2
  J2 --> L1
  subgraph lane_n7["N7 later"]
    A4["N7 A4: ArrowIPC compute on vector lanes"]
    V4["N7 V4: u8, i8, 16-bit, u32, u64, f16 lanes<br/>front end queue, then x2 backend agents"]:::multi
  end
  subgraph lane_n8["N8 GPU later"]
    G1b["N8 G1b: on gpu, gpu kernel fn<br/>front end queue"]:::queue --> G2["N8 G2: WGSL backend, wgpu-native host"] --> G24["N8 G2w web host, G4 workgroup and barriers<br/>x2 agents"]:::multi --> G6["N8 G6: shared middle layer, kernel and array levels<br/>1 agent"] --> G12["N8 G12: bf16, fp8, i4, tf32, mixed-precision mma<br/>front end queue, then one agent per backend"]:::queue --> G13["N8 G13: matrix opcodes, tile and array levels<br/>Tier 0, vfy, front end"]:::queue --> G7["N8 G7 to G11: SPIR-V, PTX, MSL, StableHLO, AMDGCN<br/>one agent per backend"]:::multi
  end
  G7 --> END
  J2 --> A4
  J2 --> V4
  J2 --> G1b
  A4 --> END
  V4 --> END
  O6 --> END(["Later: N3 C3 opt passes, C5 shared backend modules, T6, package phases 2 and 3, U0 and G of learn-from-blood"])
  L5 --> END
```

### 9.3 Per item

| Item | Sequential or parallel | Agents | Split by | Depends on | Conflicts with (do not run together) |
|---|---|---|---|---|---|
| N7 R1 to R4 rename to `arena`, `TextPool` | stop the world, first after the merges | 1 | | waiting branches merged; D-R1 | everything |
| N7 V0 ISA design of lanes | parallel (document) | 1 | | | |
| N7 V1 lanes in Tier 0, vfy, front end | front end queue and ISA queue | 1 | | V0 approved; N3 C1 | other front end items |
| N7 V2 lanes in x64 | backend queue, after N3 C2 | 1 | | V1, C2 | everything in `x64.rux`, `x6/` |
| N7 V3 lanes in aarch64, wasm | parallel, joined with N3 C4 | 2 | one per backend (each agent does C4 and V3 for its backend) | V1, C2 | N1 W items while the wasm agent works |
| N7 V4 other lane types | front end queue, then backends in parallel | 1, then 2 | as V1 to V3 | V3 | as V1 to V3 |
| N7 A1, A2 ArrowIPC | parallel | 2 | A1 memory layout and compute, A2 Flatbuffers and IPC | R | |
| N7 A3 gates with pyarrow | parallel | 1 | | A1, A2; pyarrow on the gate machine | |
| N7 A4 compute on lanes | parallel | 1 | | A3, V2 | speed runs (lock) |
| N8 G0, G1 struct layout, `Gpu` capability, simulator | parallel | 2 | G0 in `rux/gpu/abi`, G1 in the library and runtime | N7 R, N7 V1 (`f32`), N5 Q9a | |
| N8 G1b `on gpu`, `gpu kernel fn` | front end queue | 1 | | G1 | other front end items |
| N8 G2 WGSL backend, wgpu-native host | sequential | 1 | | G1, G1b; a GPU on the owner's machine (D-G5) | none (new folder `rux/gpu/`) |
| N8 G2w web host, G4 workgroup and barriers | parallel | 2 | web host (shares N1 W4), barrier rules (proof) | G2 | G4 is in the proof kernel queue |
| N8 G6 shared middle layer of the accelerator backends | sequential | 1 | | G2 and a second backend in view | changes to `rux/gpu/ir/` go through this agent |
| N8 G12 accelerator number types and mixed-precision `mma` | front end queue (ISA profile `minor = 2`, Tier 0 reference), then backends | 1, then one per backend | | G6; N7 V1 | other front end items |
| N8 G13 matrix opcodes (tile and array levels) | ISA queue and front end queue | 1 | | V0 (same ISA change), G12 | other front end items; CPU lowering then goes to the x64 and aarch64 backend queues, GPU lowering into each of G7 to G11 |
| N8 G7 to G11 SPIR-V, PTX, MSL, StableHLO, AMDGCN | parallel | one per backend | one folder per backend (`rux/gpu/<backend>/`) | G6; lanes `bf16` (N7 V4); hardware or cloud for real runs (owner approves rentals) | none between backends; middle layer through G6's owner |
| N4 libraries (section 5 of rewrite-oss.md) | parallel inside | several per library | one hot function per agent, one repository per library | O2 scripts; N7 lanes; ggml needs N8 backends | speed runs (lock) |
| Zig oracle port (running) | parallel with everything (adds `rux/oracle/` only) | 1 | | | none; after its merge every language change updates the oracle in the same step |
| N3 A1, A5, A6 measuring tools and baseline | parallel | 1 | | merges done | speed runs of other items (lock) |
| N3 A2 to A4 node map, `rul prof`, per opcode | backend queue (small change in `x64`) | 1 | | A1 | N3 C2, N3 B3 on x64, N6 L1 |
| N3 B1, B2 report of unproved obligations | parallel | 1 | | merges done | edits to `rux/bootstrap.sh` (rulc) |
| N3 B3 fix obligations per tool | parallel across tools | up to 4 | one agent per tool: asm, vfy, x64 (before C2), wasm, opt, tier0 and tier2, link and decompile, cli; `rux.rux` last, alone | B2 | the agent on x64 conflicts with C2 and A2; the agent on `rux.rux` conflicts with the front end queue |
| N3 B4 kernel capacity for `rux.rux` | proof kernel queue | 1 | | B3 | T6, proof of 78 and `@bound` |
| N3 C1 front end hot spots | front end queue | 1 | | A6 | every other front end item |
| N3 C2 register allocation | backend queue | 1, not split (one design, golden bytes change at once) | | A2 to A4 | everything in `x64.rux`, `x6/` |
| N3 C3, C4 | parallel after C2 | 2 | one per backend (aarch64, wasm) | C2 | N1 W items while C4 changes `rux/wasm/` |
| N5 Q9a `try` | front end queue, first | 1 | | E10 to E15 answered | other front end items |
| N5 Q9b arena | parallel with the backend lane | 1 | | Q9a | Q9c (same callers) |
| N5 Q9c bytes, deque | parallel inside | 3 | by folder: `stdlib/zig`, `rux/tests/rux` first half, second half; the rewrite tool first by one agent | Q9b | each other only by folder; seed refresh by one agent at the end |
| 78, `@bound`, P2 `mem <N>` | front end queue, plus proof kernel | 1 | | owner's decisions (crash-proof plan, section 6) | other front end items; T6 |
| X1 Gen, X3 `Io.sim` | parallel | 2 | X1 in the driver (`rux/cl/rtest.rux`), X3 in `stdlib` | merges done | X3 needs Q2 (done) |
| X2 `cap(...)` on functions | front end queue | 1 | | | other front end items |
| X4 deterministic scheduler | with N1 W6 | 1 | | X1 | the runtime (`x6/rt.rux`) is in the backend queue |
| Q3 to Q5 `res_` socket and channel calls | front end queue | 1 | | Q9a (so the new calls can use `try`) | other front end items |
| N1 W1, W2, W3, W5 | parallel | 1 | | merges done | N3 C4 on wasm |
| N1 W4 browser host | parallel | 1 | | | |
| N1 P1 to P3 site | parallel | 1 | | W1, W4; P3 needs N3 A | |
| N1 P4 publish | owner | | | owner's yes | |
| N2 B0, B1 skill | parallel | 1 | | B1 needs N3 A | |
| N2 B2 buffer parameters | front end queue, then backend queue | 1 | | D-A2 | front end and backend items |
| N2 B3 = N4 O1 zlib pilot | sequential | 1 | | B1, B2 | speed runs (lock) |
| N4 O2 to O5 sqlite | O4 parallel inside | 1 coordinator plus about half the cores | one unit per agent, one worktree per unit, coordinator merges | O1, N3 C2 | speed runs (lock); no agent edits the compiler, a missing feature becomes an issue |
| N6 L0 | parallel, read only | 1 | | | |
| N6 L1 | front end and backend queues | 1 | | N2 B2, N3 C2 | front end and backend items |
| N6 L2 to L5 | L3 parallel inside | up to 3 | one library per agent | L1; L3 reuses N4 | speed runs (lock) |
| T6 cost of data-dependent exits | proof kernel queue | 1 | | its plan document | B4, 78 proof |
| Editor E3 to E7 | parallel | 1 | | | the front end queue only if a word list changes |
| Package phases 2 and 3 | after the plan document `package-plan-2-3.md` | 1 | | owner's decisions (done) | front end queue for manifest checks in `rux/rx/pkg.rux` |

### 9.4 How several agents work together

- **One worktree per agent**, one branch per step (`claude/<item>-<step>`), created from the head of `develop` of that day. An agent never edits another agent's worktree.
- **Owner of each file.** Before a wave starts, the coordinating agent writes the table of 9.1 for that wave: which agent owns the front end, the backend, the proof kernel, each golden folder. An agent that needs a change in a file it does not own writes a note to the owner instead of editing it.
- **Merge order.** Queues merge in their order; other branches merge in any order, but each rebases onto the new `develop` and runs its gates again before the owner merges. The owner merges (no agent pushes to `develop`), as now.
- **Gates.** Each branch runs the gates of section 3 that its files touch; the full list runs once on `develop` after each merge. Speed numbers come only from runs under the measuring lock.
- **How many at once.** A bootstrap takes about 1 minute 40 seconds of one CPU (measured 2026-12-28, section N3), and the full gate list several times that. On a machine with C cores, about C / 2 agents at once leaves room for gates; 2 cores stay free when speed is being measured. The owner's machine decides (D-O2).
