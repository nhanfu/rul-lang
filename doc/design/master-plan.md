# Master plan: index of the open work

One line per item: where its plan lives, where it stands, what comes next. The detail, the steps and the open decisions are in each item's document. Where a status here and a status in an item's document differ, the item's document is right and this line must be corrected. Nothing is pushed to a remote unless the owner says so.

Other files of the master plan:
- `doc/design/roadmap.md`: suggested order, the activity diagram (what runs in sequence, in parallel, on several agents), the table per item, how agents work together, and the decisions of N1 to N8 in one table.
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
| Errors as values (`SysResult`) | `error-handling.md` | P1 to P3, R7', Q1, Q2 DONE; rest of P4, Q3 to Q8 PLANNED | next phase |
| Allocation errors and `try` (N5) | `error-handling.md` 12 | PLANNED | E10 to E15; then Q9a, Q9b |
| Crash-proof: prove the absence of program crashes | `crash-proof-plan.md` | IN PROGRESS: P0, P1 for 72, 73, 74 and `!=`, P3 for Linux x86_64, P3b Q1 and Q2 done | decide 78 and `@bound`, P2 (`mem <N>`), P3 for the other backends |
| Kernel proof gap: `!=` on integers in contracts | `rux-proof.md` | NOT STARTED as of 2026-12-27 (D-P104 has since added `!=` guards; check what is left) | a small red test first |
| Editor support | `tooling-plan.md` | E0 to E2 DONE; E3 to E7 PLANNED; not published until the licence is decided (U5, T8) | E3 |
| Package manifest | `package-config.md` | phase 1 DONE; phases 2 and 3 PLANNED (decisions taken, `plan-history.md` 1.4) | write `package-plan-2-3.md` |
| Cross-checker (Python, Lean) | `crosskernel-and-cost.md`, `crosskernel-lean.md` | DONE (P0 to P5) | none |
| Math library | `math-library.md` | DONE, four open needs of the proof tools | see that document |
| Allocator, the other plan | `rux-allocator.md` on branch `rux-allocator-zig017` | kept unmerged as a reference (U4) | use it when allocator phase 3 is planned |
| Zig-style tests in source | `rux-test.md` | S1 to S7 DONE; X1 to X4 PLANNED | X1 |
| Lessons from Blood | `learn-from-blood.md` | waves 1 to 3 DONE (merged into `develop`, for example `packages/verify`, `rux/check_verify.sh`); UI (D), GPU (G, now N8) and the rest proposed | see that document |
| N1. Intro site and wasm fixes | `rux-site.md` | PLANNED | D-S1, D-S2; W1, W4 |
| N2. Skill `rux-anything` | `rux-anything.md` | PLANNED | D-RA1, D-RA2; B1 |
| N3. Compiler speed, generated code, the compiler's own proof | `compiler-perf-safety.md` | PLANNED; measured: front end 24.6 s on `rux.rux`, no register allocation in `x64` | D-C1; A1 to A6, B1, B2 |
| N4. Rewrite zlib, sqlite, then C/C++ libraries and GPU kernels | `rewrite-oss.md` | PLANNED; no agent started | after N2 B2 and N3 C2; D-O1 to D-O7 |
| N6. Move Linux kernel functions to Rux one at a time | `linux-migrate.md` | PLANNED (future) | L0 any time; D-L1 to D-L6 |
| N7. One memory concept `arena`, `ArrowIPC`, vector lanes | `arena-arrow-lanes.md` | PLANNED; decided by the owner | rename (R1 to R4) first after the merges; D-R, D-V, D-AW |
| N8. GPU, TPU and other accelerators, number types, matrix opcodes | `gpu.md` | PLANNED | after N7 V1 and N5 Q9a; D-G1 to D-G12 |

## Milestones

No calendar dates: each milestone comes after the one before it, and the line under it says what it unlocks.

```mermaid
flowchart LR
  classDef ms fill:#dbeafe,stroke:#1d4ed8,color:#111
  M0(["M0 Review and merges<br/>this plan, Zig oracle port"]):::ms
  M1(["M1 One name: arena<br/>N7 rename"]):::ms
  M2(["M2 Compiler measured and proved, try<br/>N3 A, B; N5"]):::ms
  M3(["M3 Site and rux-anything v0<br/>N1; N2 B1"]):::ms
  M4(["M4 Fast code<br/>register allocation, lanes i64 i32 f32, buffer parameters"]):::ms
  M5(["M5 First GPU results, ArrowIPC<br/>N8 G0 to G2; N7 A"]):::ms
  M6(["M6 Speed shown on real code<br/>zlib, sqlite, libraries; Linux CRC"]):::ms
  M7(["M7 Every accelerator<br/>SPIR-V, PTX, MSL, TPU; matrix opcodes"]):::ms
  M0 --> M1 --> M2 --> M3 --> M4 --> M5 --> M6 --> M7
```

## Activity (big items only)

Lanes under a fork run at the same time; a join waits for all of them. The detailed diagram, with the queues and agent counts, is in `roadmap.md`.

```mermaid
flowchart TD
  classDef fork fill:#111,stroke:#111,color:#fff
  classDef alone fill:#fde68a,stroke:#b45309,color:#111
  ZO["Zig oracle port, running"] --> REV
  REV["Owner reviews and merges"] --> REN["N7 rename to arena<br/>alone, stops other work"]:::alone --> F1
  F1(["fork"]):::fork
  F1 --> W1a["N5 try and N3 compiler proof<br/>front end queue"]
  F1 --> W1b["N3 measuring"]
  F1 --> W1c["N1 wasm fixes and site"]
  F1 --> W1d["N2 rux-anything skill"]
  F1 --> W1e["N7 ArrowIPC and ISA design"]
  W1a --> J1
  W1b --> J1
  W1c --> J1
  W1d --> J1
  W1e --> J1
  J1(["join, fork"]):::fork
  J1 --> W2a["N3 register allocation, N7 lanes"]
  J1 --> W2b["N2 buffer parameters, zlib pilot"]
  J1 --> W2c["N8 GPU groundwork and WGSL"]
  W2a --> J2
  W2b --> J2
  W2c --> J2
  J2(["join, fork"]):::fork
  J2 --> W3a["N4 sqlite and C/C++ libraries<br/>several agents"]
  J2 --> W3b["N6 Linux functions"]
  J2 --> W3c["N8 accelerator backends, number types, matrix opcodes"]
```

## Order

In short (detail and diagram in `roadmap.md`): first the owner reviews and the waiting branches merge; then the rename of N7 runs alone; then wave 1 (front end queue starting with `try`, the compiler's own proof, measuring, wasm and site, skill, test extensions, ISA design of lanes, `ArrowIPC`), wave 2 (front end speed, buffer parameters, register allocation, library results, channels on wasm, GPU groundwork), wave 3 (sqlite and libraries with several agents, Linux functions, more lanes, accelerator backends).

## Open decisions for the owner

Each group is decided in its own document, with a recommendation:

| Ids | About | Document |
|---|---|---|
| 78 and `@bound`, `mem <N>`, `--dev`, `SIGTERM`, `fsync` | crash-proof plan | `crash-proof-plan.md` 6 |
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
