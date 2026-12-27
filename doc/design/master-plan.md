# Master plan: what is open, in one place

This document is the index for the open work. Each line points to the document that holds the detail. Nothing here is pushed to a remote unless the user says so.

Status words:
- DONE: merged into `rux-primitives` and checked by its gate.
- BUILT: finished on its own branch, its gates passed there, not merged.
- RUNNING: an agent is working on it, in its own worktree.
- PLANNED: a document exists, no code.
- NOT STARTED: no document yet.
- The open questions U1 to U4 of section 1.2 are answered by the user: the recommended option of each is taken (see the table).

One row can have two status words when its parts differ; the row then names the parts. The gate results of the BUILT rows come from the final reports of the agents
(`costmin.out`, `errors2.out` and `tooling.out`, outside the repository); the gates were not run again for this document.

## 1. Index of open work

| Area | Document | Status | Next step |
|---|---|---|---|
| Cost coverage (cases that are missing or weak) | cost-coverage.md, sections 1 to 10 | DONE on the branch (plan run 50fa3d5b, execution 05a5a994) | none |
| Cost minimum, lower bounds, sorting table | cost-coverage.md, section "Lower bounds and sorting"; cost-clauses.md; both in the version on branch cost-min | First phase BUILT on branch cost-min (14 commits, head 562eec34, gate check_cost 11) | merge in the order of section 1.3. Remaining after it: the linear lower bound of `sort/ok_selection` (its inner loop starts at i + 1), heap sort, bottom-up merge sort, and T6 (own row) |
| Sorting examples | examples/sort/, rux/check_sort.sh | DONE (1b7caef9, 0b3b4efb) | none |
| Join example | examples/join/nested.rux, rux/check_join.sh | DONE (9007be98) | none |
| Error handling (SysResult) | error-handling.md, in the version on branch error-result | P1 to P3 and `res_open_at` of P4 BUILT on branch error-result (7 commits: cc4ca6ce, feb17082, e1821435, a500ae2e, 37b54b24, f806ae50, 3b55f759; gates passed on 3b55f759, check_rux 691, check_proof 439). `res_read` and `res_write` of P4, and P5 to P7: PLANNED | merge in the order of section 1.3, then run the gates again |
| Editor support (highlight and language server) | tooling-plan.md, in the version on branch tooling-impl | E0 to E2 (word list, colors in VS Code, errors on save) BUILT on branch tooling-impl (12 commits, head 117d6b56, gate check_editor 65). E3 to E7 (signature on hover, go to definition, completion, tree-sitter, formatter): PLANNED. Known gap: see section 1.3, the words part of check_editor | merge in the order of section 1.3; then the licence (section 1.2) |
| Cross-checker in Python and Lean | crosskernel-and-cost.md, crosskernel-lean.md | DONE for phases P0 to P5 | none |
| Math library (min, max, ilog2, pow2) | math-library.md | DONE (098ce04b, 58201ca6), with four open needs of the proof tools | see math-library.md, section "Needs of the proof tools, found here" |
| Long files: split into modules | section 2 of this document | NOT STARTED: phase 0 was run and failed (section 2.4). Limit and order decided by the user | decide how a module may share state with the program, section 2.4 |
| Kernel proof gaps (`!=` on integers in contracts) | rux-proof.md | NOT STARTED; found in cost-coverage | a small red test first |
| Package manifest and sandbox (package.toml) | package-config.md; example in doc/design/examples/rux-package.example.toml | Phase 1 (package folder compiled with the program, caps checked) RUNNING on branch package-phase1, worktree package1. Phase 2 (artifact) and phase 3 (process isolation): PLANNED, sections 0 and 2.3 of package-config.md. Approval of the direction and the name of the program manifest: DECISION FOR THE USER (section 1.2) | when the report of phase 1 is in: check the gate check_package, then merge (section 1.3). Decided by the user: `packages/http`, `tls`, `sqlite` and `ws_frame` are not converted for now. Level 2 of the sandbox (paths and hosts, defined in package-config.md, section 4) has no plan yet. Open points of the earlier review: package-config.md, section 6 |
| Cost of data-dependent exits (T6): lower bounds for loops with break, return or a second condition, cost by a data quantity such as inversions, and the tight case by a named input | cost-coverage.md, section "Lower bounds and sorting", item T6; section 1.1 of this document | NOT STARTED; its own item (decided by the user), after the fixed-loop phase of cost_min is merged | write the plan for T6 as its own document, then decide the order with the user |
| Licence and publishing of the editor extension | tooling-plan.md, section 8 | DECISION FOR THE USER | none until decided |
| Memory allocator, the other plan | rux-allocator.md, in the version on branch rux-allocator-zig017 (1 commit, aea395d3) | DECIDED by the user (U4, option b): kept unmerged as a reference. The rux-allocator.md of `rux-primitives` is a different plan: its phases 1 and 2 are DONE (3d84559e, fc2733ec), its phase 3 is not | take what is useful when phase 3 is planned, then drop the branch |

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
| U5 | Licence and publishing of the editor extension | tooling-plan.md, section 8 | tooling-plan.md, section 8 |
| U6 | Should a gate enforce the limit of 2000 lines once the split is done? | (a) yes, with the exceptions written down; (b) no | (a) |

The questions about the manifest itself are in package-config.md, section 5.

## 1.3 Merging the branches

Trial merges with `git merge-tree`, at the heads bbc0a2e3 (rux-primitives), 562eec34 (cost-min), 3b55f759 (error-result), 117d6b56 (tooling-impl) and 1f6326dc (package-phase1, still RUNNING):
- Each branch alone merges into `rux-primitives` without a conflict.
- Of the pairs of branches, only cost-min with error-result conflicts: one place, in `rux/rux.rux`, the constants of the memory slots before `OB_TOT`. Both branches take the same free
  slots from 10597511, so the merge must place one group after the other and compute `OB_TOT` again. Taking one side is wrong.
- `tools/crosskernel/check.py` does not conflict. It has 1200 lines on `rux-primitives` and on cost-min, the limit set in `crosskernel-and-cost.md`, so nothing can be added to it.
- package-config.md was changed on `rux-primitives` after 1f6326dc, and the brief of phase 1 asks that branch to edit it too. Expect a conflict there.

Words part of check_editor: `tools/editors/gen.py --check` of tooling-impl was run on the `rux.rux` and `asm.rux` of each branch. It passes for `rux-primitives` and fails for the three others:

| Branch | Missing in `tools/editors/words.json` |
|---|---|
| cost-min | `cost_min` |
| error-result | `SysResult`, `SysResult.Ok`, `SysResult.Err`, `res_open_at` |
| package-phase1 | the function `rx::pk_text`, which reads the source and is not listed |

Recommended order, one merge at a time, with the whole gate list of section 3 after each:
1. error-result.
2. cost-min, with the conflict above.
3. tooling-impl, with the words of the two branches before it: update `tools/editors/words.json` and run `python3 tools/editors/gen.py` in the merge.
4. package-phase1, after its report, with `rx::pk_text` added to `tools/editors/words.json` in the merge.

Counts of section 3 that change. The merge commit changes section 3 too:

| Merge | Change | Source |
|---|---|---|
| error-result | check_rux 624 to 691; check_proof 433 to 439 | `errors2.out` |
| cost-min | check_cost 10 to 11 | `costmin.out` |
| tooling-impl | new gate check_editor, 65 before the words are added | `tooling.out` |
| package-phase1 | new gate check_package, one part per directory of `rux/tests/package`: 11 at 1f6326dc; final number in the report of phase 1 | `git ls-tree` |

The counts were measured on each branch alone. That they add up after the merges is expected, not checked.

## 2. Long files (planned)

Measured on branch rux-primitives at commit 256165fa, lines of the tracked source files, without `tools/lean/` and without Markdown:

| Lines | File | Note |
|---|---|---|
| 34,912 | rux/rux.rux | compiler |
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
3. A gate for the limit: question U6 of section 1.2.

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

Open question for the user: should the module system get a way to share state (for example a region that a module exports, or a region parameter), or should the limit not apply to these files?

## 3. Gate list (for every phase in this document)

bootstrap stage 2 equal to stage 3; attack 643; attack_div 146 with only the four known lines; check_proof 433; check_oblig_format 21; check_rux 624; check_employee 20; check_employee_rules 59; check_cost 10; check_jumps 93; check_summary 17 refused; check_crosskernel 5; check_join 4; check_sort 13; rux/math/check_math.sh 3 and drift 17; tools/crosskernel/check_lean.sh 3.

These are the counts of `rux-primitives` today; section 1.3 lists what each merge changes.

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

Items in the other documents are not repeated here; this file only points to them. Where a status here and a status in another document differ, the other document is right and this one must be corrected. For work on a branch that is not merged, the document on that branch is the right one, not its copy on `rux-primitives`.

## 6. Decisions taken by the user (after the fix report)

- The existing packages (`packages/http`, `tls`, `sqlite`, `ws_frame`) stay as linked units. Conversion waits for the phase 2 and 3 design (package-config.md, section 0). Recommended by the assistant and accepted.
- The growth of `rux/rux.rux` from the package phase 1 (about 1,225 lines, now 36,137) is accepted for now. A refactor plan for the compiler is to be made later, and run last, after the other work in this document.

## 7. Open issues from the code review of 9e8c2df8

None of them is fixed.

- C1 (important): a file inside a package's folder can be used as a module by a name that is not the package's name. Reproduced: a package `greet` with path `pk/greet` uses `lib.extra` (a file under a different package's path) and calls a hidden function. Fix: when a module file is found, refuse it if it lies inside the path of any dependency. Open decision: may a package use a module in its own folder (recommendation: no).
- C2 (important): the editor language server reports a wrong error on a valid package file (a file with `cap`, `export fn` or `extern` is classed as a linked file in `tools/editors/lsp/checks.py`, functions `kind_of` and `link`). check_editor does not catch it. Fix: with `package.toml` beside the file, check it with `--package` and find modules from the folder with `rux.toml`.
- C3 (nit): a path that is a symbolic link may point outside the project (`package-config.md` states this as a known limit).
- C4 (nit): a dangling `rux.toml` symbolic link is treated as no manifest; the spec says a manifest is never ignored silently.
- C5 (nit): the editor words file does not check the table of capability words (`K_PK_CAPS` and the other `K_PK` tables) against the capability group.
