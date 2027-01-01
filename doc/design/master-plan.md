# Master plan: index of the open work

One line per item: where its plan lives, where it stands, what comes next. The detail, the steps and the open decisions are in each item's document. Where a status here and a status in an item's document differ, the item's document is right and this line must be corrected. Nothing is pushed to a remote unless the owner says so.

Other files of the master plan:
- `doc/design/roadmap.md`: suggested order, the activity diagram (what runs in sequence, in parallel, on several agents), the table per item, how agents work together, and the decisions of N1 to N8 in one table.
- `doc/design/chore-plan.md`: lỗi còn mở và việc dở dang (đo ngày 2026-12-28), và cách chia việc cho agent (mục 8).
- `doc/design/gates.md`: the gate list and the last known counts.
- `doc/design/plan-history.md`: finished parts and decisions already taken (repository layout, the split of the long files, review C1 to C5, U1 to U7, merges, the package decisions), and the full index as it stood on 2026-12-28.
- `doc/design/cost-t6.md`: data-dependent cost (T6).

Status words: DONE (on `develop`, checked by its gate), BUILT (finished on a branch not merged yet), RUNNING (an agent works on it), PLANNED (a document, no code), NOT STARTED (no document), DECISION (waits for the owner).

## Open and recent work

| Item | Document | Status | Next step |
|---|---|---|---|
| Repository layout (`rux/`, `tools/`, `doc/`) | `doc/layout.md` | DONE, also the paths in `selfhost.yml` (on `develop` since `claude/master-plan-issues` was merged on 2026-12-28); the workflow still runs only for the branches `selfhost` and `selfhost-*` | none |
| Split of the long files | `module-state.md`; history in `plan-history.md` 2 | DONE on `develop`: all twelve files split into modules, `check_lines` has no exception | none |
| Review findings C1 to C5 | `plan-history.md` 7 | DONE on `develop` (merged with `claude/master-plan-issues`) | none |
| Cost coverage; `cost_min` for straight code, branches, calls, fixed loops | `cost-coverage.md`, `cost-clauses.md` | DONE | the other lower bounds: `sort/ok_selection`, heap sort, bottom-up merge sort |
| Data-dependent cost (T6) | `cost-t6.md` | NOT STARTED | its plan document |
| Sorting and join examples | `examples/sort`, `examples/join` | DONE | none |
| Errors as values (`SysResult`) | `error-handling.md` | P1 to P3, R7', Q1 to Q6 DONE; Q7, Q8 put off by the owner; Q9 see N5 | none until the owner asks for Q7, Q8 |
| Allocation errors and `try` (N5) | `error-handling.md` 12 | E10 to E15 decided (the recommendations); Q9a `try` DONE; Q9b `strpool` and the deque part of Q9c BUILT on `claude/master-plan-next` | owner merges; `bytes` of Q9c needs a decision (a `switch` at about 800 calls, or keep the old behaviour under a second name) ; then Q9d |
| Crash-proof: prove the absence of program crashes | `crash-proof-plan.md` | DONE on `develop` (`claude/chore` merged 2026-12-29): `@bound` and `@depth` proved, 78 closed without DIVERGE, `mem N`, `trap NN:` on every backend, the trap table (P4) | 75, 76, 77 have no obligation yet |
| Kernel proof gap: `!=` on integers in contracts | `rux-proof.md`, `chore-plan.md` B1 | DONE on `develop` | none |
| Chore: open bugs, coroutine cancellation, module gaps, crash-proof leftovers, stale gates and docs | `chore-plan.md` | DONE on `develop` (CI dropped, ArrowIPC deferred by the owner, 2026-12-28) | open: growth laws of `pow2`, `ilog2`; D-CH7 (O2) put off |
| Editor support | `tooling-plan.md` | E0 to E2 DONE; E3 to E7 PLANNED; not published until the licence is decided (U5, T8) | E3 |
| Package manifest | `package-config.md` | phase 1 DONE; phases 2 and 3 PLANNED (decisions taken, `plan-history.md` 1.4) | write `package-plan-2-3.md` |
| Cross-checker (Python, Lean) | `crosskernel-and-cost.md`, `crosskernel-lean.md` | DONE (P0 to P5) | none |
| Math library | `math-library.md` | DONE; of the four needs of the proof tools three are DONE, the fourth partly | growth laws of `pow2`, `ilog2` |
| Allocator, the other plan | `rux-allocator.md` on branch `rux-allocator-zig017` | kept unmerged as a reference (U4) | use it when allocator phase 3 is planned |
| Zig-style tests in source | `rux-test.md` | S1 to S7 DONE; X1 to X4 PLANNED | X1 |
| Lessons from Blood | `learn-from-blood.md` | waves 1 to 3 and `claude/blood-rest` (UI, libraries, refined types, `@derive(Json)`, typed holes) DONE on `develop` | see that document |
| N1. Intro site and wasm fixes | `rux-site.md` | PLANNED | D-S1, D-S2; W1, W4 |
| N2. Skill `rux-anything` | `rux-anything.md` | PLANNED | D-RA1, D-RA2; B1 |
| N3. Compiler speed, generated code, the compiler's own proof | `compiler-perf-safety.md` | A1, A5, A6, B1 to B3 DONE on `develop`; A2, A3 (`x64 --map`, `rul prof`) BUILT on `claude/master-plan-next`; B4 and C (speed) NOT STARTED; measured: front end 24.6 s on `rux.rux`, no register allocation in `x64` | owner merges; C1 front end hot spots, C2 register allocation |
| N4. Rewrite zlib, sqlite, then C/C++ libraries and GPU kernels | `rewrite-oss.md` | PLANNED; no agent started | after N2 B2 and N3 C2; D-O1 to D-O7 |
| N6. Move Linux kernel functions to Rux one at a time | `linux-migrate.md` | PLANNED (future) | L0 any time; D-L1 to D-L6 |
| N7. One memory concept `arena`, `ArrowIPC` (generic `Arrow<T>`, replaces `Arena<T>`), vector lanes | `arena-arrow-lanes.md` | the rename is DONE on `develop`; `ArrowIPC` deferred; lanes PLANNED | A0; D-R, D-V, D-AW |
| N8. GPU, TPU and other accelerators, number types, matrix opcodes | `gpu.md`, `gpu-rux.md` | DONE in part on `develop`: kernel syntax, CPU simulator, WGSL, wgpu host through a C bridge, `gpu_sum`, workgroup memory and `gpu_barrier`, `gpu struct` with one layout for CPU and WGSL, SPIR-V run directly on Vulkan | a run on a real GPU; after N7 V1: real `f32` lanes; D-G3 to D-G12 |

## Colours

The milestone and activity diagrams colour each item by how it can be worked on:

![Legend](../assets/plan/legend-en.svg)

- yellow: one agent, in sequence (usually because it goes through the front end queue or a shared folder);
- green: can be split across several agents working in parallel (the count is in the box);
- grey: the owner's part (review, merge, rent hardware, publish);
- red: one agent, and every other piece of work stops meanwhile.

The same colours are used in `gpu.md`. The diagrams are SVG files in `doc/assets/plan/`, drawn by `tools/docs/plan_svg.py`; change the data there and run `python3 -I tools/docs/plan_svg.py`.

## Milestones

No calendar dates: each milestone comes after the one before it. Inside each milestone are its items.

![Milestones M0 to M7](../assets/plan/master-milestones.svg)

## Activity (big items only)

Lanes under a black bar (fork) run at the same time; the next black bar (join) waits for all of them. Colours as above. The detailed diagram, with the queues and agent counts, is in `roadmap.md`.

![Activity of the big items](../assets/plan/master-activity.svg)

## Order

In short (detail and diagram in `roadmap.md`): first the owner reviews and the waiting branches merge; then the rename of N7 runs alone; then wave 1 (front end queue starting with the unsound cases of `chore-plan.md` (B1 to B3) and then `try`; the other chores in parallel; the compiler's own proof, measuring, wasm and site, skill, test extensions, ISA design of lanes, `ArrowIPC`), wave 2 (front end speed, buffer parameters, register allocation, library results, channels on wasm, GPU groundwork), wave 3 (sqlite and libraries with several agents, Linux functions, more lanes, accelerator backends).

## Open decisions for the owner

Each group is decided in its own document, with a recommendation:

| Ids | About | Document |
|---|---|---|
| 78 and `@bound`, `mem <N>`, `--dev`, `SIGTERM`, `fsync` | crash-proof plan | `crash-proof-plan.md` 6 |
| D-CH1 to D-CH7 | chores | `chore-plan.md` 8.1 |
| E10 to E15 | `try` and allocation errors | `error-handling.md` 12.4 |
| D-C1 to D-C5 | compiler measuring, proof, speed | `compiler-perf-safety.md` 7 |
| D-S1 to D-S4 | site | `rux-site.md` 6 |
| D-RA1 to D-RA4 | rux-anything | `rux-anything.md` 6 |
| D-O1 to D-O7 | rewriting projects, libraries, GPU kernels | `rewrite-oss.md` 6 |
| D-L1 to D-L6 | Linux functions | `linux-migrate.md` 7 |
| D-R1 to D-R4, D-V1 to D-V4, D-AW1, D-AW2 | `arena`, lanes, `ArrowIPC` | `arena-arrow-lanes.md` 6 |
| D-G1 to D-G12 | GPU and accelerators | `gpu.md` 12 |
| package questions | manifest | `package-config.md` 5 and 6 |
| T8 | licence of the editor extension | `tooling-plan.md` |

Decisions already taken (U1 to U7 and the package decisions) are in `plan-history.md`.
