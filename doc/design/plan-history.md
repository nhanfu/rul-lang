# Master plan: history and finished parts

Moved out of `doc/design/master-plan.md` on 2026-12-28, without change of text, when the master plan became a short index. Section numbers below are those of `master-plan.md` before it was cut down on 2026-12-28, so that older references ("master plan, section 2.4") still point to the right text here. Sections that moved elsewhere: 1.1 is `cost-t6.md`, 3 is `gates.md`, 8 and 9 are `roadmap.md`, and 1.2, 1.3, 1.4, 2, 4, 6, 7 are `plan-history.md`.

The old preamble (status words) and the full index of open work as it stood on 2026-12-28 are kept here; the short index in `master-plan.md` replaces them for day-to-day use.

## 0. Old preamble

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
| N2. Skill `rux-anything`: port a codebase to Rux piece by piece, with a gate at each step | `doc/design/rux-anything.md` | PLANNED (2026-12-28) | decisions D-RA1, D-RA2 (buffer parameters for `@c_export`); then B1 |
| N3. Compiler: speed, quality of generated code, no-crash proof of the compiler itself | `doc/design/compiler-perf-safety.md` | PLANNED (2026-12-28). Measured: front end 24.6 s on `rux.rux` (asm 0.55, vfy 0.22, x64 0.77); `x64` has no register allocation; `rulc` without `--allow-unverified` refuses `asm.rux` and `vfy.rux` | decision D-C1; then A1 to A6 and B1, B2 |
| N4. Rewrite open-source projects (pilot zlib, then sqlite, then well-known C/C++ libraries: xxHash, BLAKE3, zstd, simdjson, libpng, libjpeg-turbo, GEMM, FFT, RE2, ggml; peak-speed GPU kernels: CUTLASS-style GEMM, FlashAttention, Marlin) with rux-anything, several agents on the owner's Linux machine | `doc/design/rewrite-oss.md` (libraries in section 5) | PLANNED (2026-12-28). No agent started | after N2 B2 and N3 C2; decisions D-O1 to D-O5 |
| N5. Allocation errors as values, and `try` as in Zig (error propagation, no exceptions) | `doc/design/error-handling.md`, section 12 (phase Q9); `rux-allocator.md` D-A13 | PLANNED (2026-12-28). Found: `bytes::push` drops a byte without a word when the buffer is full; 24 of 56 `arena::push`/`copy` calls drop the result | decisions E10 to E15; then Q9a (`try`), Q9b (arena) |
| N6. Move parts of the Linux kernel to Rux one function at a time, the rux-anything way (not a rewrite) | `doc/design/linux-migrate.md` | PLANNED (2026-12-28), future plan only | after N2 and N4; L0 (choose a kernel version and check the candidates) can come at any time; decisions D-L1 to D-L6 |
| N7. One memory concept named `arena` (the keyword `region` and the v0.4 ISA arena become one), a column store `ArrowIPC` after Apache Arrow, vector lanes for every number type | `doc/design/arena-arrow-lanes.md` | PLANNED (2026-12-28), decided by the owner: rename everything to `arena`, add `ArrowIPC`, add lanes. `region` appears 24,438 times in 1,786 `.rux` files | the rename (R1 to R4) right after the waiting branches merge, alone; decisions D-R1 to D-R4, D-V1 to D-V4, D-AW1, D-AW2 |
| N8. GPU and other accelerators | `doc/design/gpu.md` (the plan lives there; this row only points to it) | PLANNED (2026-12-28). Placement in the `arena` declaration (`on gpu`, `on workgroup`), explicit copies, WGSL through wgpu first, a CPU simulator first; then a backend per accelerator on one shared middle layer: SPIR-V (Vulkan), PTX (CUDA), MSL (Metal), StableHLO (TPU), AMDGCN (`gpu-backends.md` section 9); accelerator number types `bf16`, `fp8`, `i4`, `tf32` mode and mixed-precision `mma` (`gpu-types.md` section 10); matrix opcodes in the `.rl` ISA, tile level and array level, profile `minor = 2` (`gpu-matrix.md` section 11) | after N7 V1 (`f32`) and N5 Q9a (`try`); decisions D-G1 to D-G7 |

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
