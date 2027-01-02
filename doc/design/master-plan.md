# Master plan: index of the open work

One line per item: where its plan lives, where it stands, what comes next. The detail, the steps and the open decisions are in each item's document. Where a status here and a status in an item's document differ, the item's document is right and this line must be corrected. Nothing is pushed to a remote unless the owner says so.

Other files of the master plan:
- `doc/design/roadmap.md`: suggested order, the activity diagram (what runs in sequence, in parallel, on several agents), the table per item, how agents work together, and the decisions of N1 to N8 in one table.
- `doc/design/chore-plan.md`: lỗi còn mở và việc dở dang (đo ngày 2026-12-28), và cách chia việc cho agent (mục 8).
- `doc/design/gates.md`: the gate list and the last known counts.
- `doc/design/plan-history.md`: finished parts and decisions already taken (repository layout, the split of the long files, review C1 to C5, U1 to U7, merges, the package decisions), and the full index as it stood on 2026-12-28.
- `doc/design/cost-t6.md`: data-dependent cost (T6).

Status words: DONE (on `develop`, checked by its gate), BUILT (finished on a branch not merged yet), RUNNING (an agent works on it), PLANNED (a document, no code), NOT STARTED (no document), DECISION (waits for the owner).

## Paused on 2027-01-02: where each unfinished item stands

The owner moved all effort to the FTLC port. `develop` is at `ff835cf17`; what follows it is on
`claude/master-plan-next` only.

| Item | State |
|---|---|
| Recursion under `DIVERGE` traps 78 (D-P129, F2) | done on Linux x86-64, not in `develop`; not done for `aarch64`, wasm, Windows. `fib` is about 25% slower (reported by the helper, not re-measured) |
| `asm fn` (AS1, AS2, x86 encoder) | checker works on separate `.rasm` files; Rux programs cannot use `asm fn` yet and D-N56 (a contract of `asm fn` may name `len(r)`) is decided, not done: `asm-memory-safety.md` section 12. AS3, AS4 not started |
| A wrong `requires` in a `--shared` export | open: it kills the calling C program |
| No-crash table (full coverage, item 3) | not started |
| Traps 75 and 77 | open |
| Overflow trap (D-N53, D-N55) | flag `--overflow-trap`, off until the code is faster |
| Compiler speed (S1 to S5) | not started |
| Port of assemblium (N9) | SHA-256 and ChaCha20 only |
| N4, N8 | need a new repository or a GPU from the owner |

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
| Allocation errors and `try` (N5) | `error-handling.md` 12 | Q9a to Q9d DONE (Q9d on `claude/master-plan-next`) | none |
| Crash-proof: prove the absence of program crashes | `crash-proof-plan.md` | DONE on `develop` (`claude/chore` merged 2026-12-29): `@bound` and `@depth` proved, 78 closed without DIVERGE, `mem N`, `trap NN:` on every backend, the trap table (P4) | 75, 76, 77 have no obligation yet |
| Kernel proof gap: `!=` on integers in contracts | `rux-proof.md`, `chore-plan.md` B1 | DONE on `develop` | none |
| Chore: open bugs, coroutine cancellation, module gaps, crash-proof leftovers, stale gates and docs | `chore-plan.md` | DONE on `develop` (CI dropped, ArrowIPC deferred by the owner, 2026-12-28) | open: growth laws of `pow2`, `ilog2`; D-CH7 (O2) put off |
| Editor support | `tooling-plan.md` | E0 to E6 DONE (E3 to E6 on `claude/master-plan-next`); E7 PLANNED; not published until the licence is decided (U5, T8) | E7 |
| Package manifest | `package-config.md`, `package-plan-2-3.md` | phase 1 DONE; phase 2 (`rux.lock`) DONE on `claude/master-plan-next`; phase 3 PLANNED | P1: seccomp filter from `caps` |
| Cross-checker (Python, Lean) | `crosskernel-and-cost.md`, `crosskernel-lean.md` | DONE (P0 to P5) | none |
| Math library | `math-library.md` | DONE; of the four needs of the proof tools three are DONE, the fourth partly | growth laws of `pow2`, `ilog2` |
| Allocator, the other plan | `rux-allocator.md` on branch `rux-allocator-zig017` | kept unmerged as a reference (U4) | use it when allocator phase 3 is planned |
| Zig-style tests in source | `rux-test.md` | S1 to S7 DONE; X1, X2, X3 (files, as the library `rux.vio`), X4 (`@sched`) DONE on `claude/master-plan-next` | virtual clock |
| Lessons from Blood | `learn-from-blood.md` | waves 1 to 3 and `claude/blood-rest` (UI, libraries, refined types, `@derive(Json)`, typed holes) DONE on `develop` | see that document |
| N1. Intro site and wasm fixes | `rux-site.md` | W1 to W5 and P1 (`site/`) DONE on `claude/master-plan-next`; not published | W6, W7, P2 to P6; publishing is the owner's |
| N2. Skill `rux-anything` | `rux-anything.md` | PLANNED | D-RA1, D-RA2; B1 |
| N3. Compiler speed, generated code, the compiler's own proof | `compiler-perf-safety.md` (section 8) | A, B1, B2, C1, C2 DONE (front end 0.5 s on `rux.rux`, register allocation in `x64`); B5 (fuzz gate) and B6 DONE on `claude/master-plan-next`; B3 partly (`vfy`, `wasm` prove; `asm` 170 open), B4 open | B3, B4: the compiler's own proof |
| N4. Rewrite zlib, sqlite, then C/C++ libraries and GPU kernels | `rewrite-oss.md` | PLANNED; no agent started | after N2 B2 and N3 C2; D-O1 to D-O7 |
| N6. Move Linux kernel functions to Rux one at a time | `linux-migrate.md` | DROPPED by the owner (2027-01-02): too large; N9 takes its place | none |
| N7. One memory concept `arena`, `ArrowIPC` (generic `Arrow<T>`, replaces `Arena<T>`), vector lanes | `arena-arrow-lanes.md` | the rename is DONE on `develop`; `ArrowIPC` deferred; lanes PLANNED | A0; D-R, D-V, D-AW |
| N8. GPU, TPU and other accelerators, number types, matrix opcodes | `gpu.md`, `gpu-rux.md` | DONE in part on `develop`: kernel syntax, CPU simulator, WGSL, wgpu host through a C bridge, `gpu_sum`, workgroup memory and `gpu_barrier`, `gpu struct` with one layout for CPU and WGSL, SPIR-V run directly on Vulkan | a run on a real GPU; after N7 V1: real `f32` lanes; D-G3 to D-G12 |
| N9. Port assemblium (a browser in x86-64 assembly) to Rux, to find what the compiler lacks | this file, section "Port of assemblium" | A0 DONE on `claude/master-plan-next` (`assemblium.md`); A1 next | A1: SHA-256, ChaCha20, Poly1305, X25519 |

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

## What is left after the run of 2027-01-02

The owner asked to finish the plan without asking (decisions in `decisions-2027-01.md`). The items below are not done; each has its reason.

| Item | Why not | What unblocks it |
|---|---|---|
| X3 beyond files, a virtual clock | X3 is done for files as the library `rux.vio` (sockets and a virtual clock are not); under `@sched` a task blocked in a system call times out | a step of its own |
| N1 W6, W7, P2 to P6 (channels in wasm, compiler in the browser, more demos) | not started | W6 can build on X4 |
| N1 publishing, editor publishing, licence (T8) | the owner's | |
| N2 `rux-anything`, N4 rewriting zlib and sqlite | B2 exists for read-only buffers (`@c_export` with `buf_ro(slot)` takes pointer and length; writable buffers stay refused, `memsafe-complete.md`); B1 has a CRC-32 pilot and B3 an LZ4 block pilot (libraries with run-time checks, programs proved); the pipeline not started; N4 needs N2 and a new repository (the owner's) | N2 B1 |
| N3 B3, B4 (the compiler proves itself) | partly: `asm`, `opt`, `vfy`, `wasm`, `aarch64` are proved (2027-01-02); `x64`, `tier0`, `tier2`, `cli` stop the proof generator ("does not support this expression"), `rux.rux` runs out of proof space | debugging the generator (`rx/obc.rux`); splitting the proof of `rux.rux` by module |
| N6 Linux functions | dropped by the owner (2027-01-02, too large); replaced by N9 | |
| N7 lanes, `ArrowIPC` | `ArrowIPC` put off by the owner (2026-12-28); lanes not started | |
| N8 GPU | the rest needs a real GPU (renting is the owner's) | |
| T6 data-dependent cost | not started | its design in `cost-t6.md` |
| Growth laws of `pow2`, `ilog2` | they are Lean theorems and this machine has no Lean; installing it is the owner's | Lean 4 |
| Package phase 3 | the plan starts it only when a real program needs it | |
| Editor E7 | E6 (colors through tree-sitter) is done on `claude/master-plan-next`, not tried in Helix, Zed or VS Code; E7 (formatter) waits until someone wants one, as its own entry condition says | |

## Memory safety and no-crash gaps (added 2027-01-02)

The owner asked to have these in the plan. A proved build should neither touch memory outside its regions nor stop with a signal; these are the places where that is not yet so.

| Gap | State | Next |
|---|---|---|
| A write past a region after a called function grew it through a region parameter | FIXED (D-P127) on `claude/master-plan-next`; also present on `develop` until merged | merge |
| An index into a `data` block, the indexes of a gather, the zero byte of `nul()` | FIXED on `claude/master-plan-next` with a run-time check (trap 71) that a proved build keeps; `rux/check_data_idx.sh`. Before, `d[100000]` ended with `Segmentation fault` | an obligation instead of the trap; review slices, `loadle64`/scan, column length, the function table |
| `a[i] = f()`: `i` is checked before `f` runs, so an `f` that shrinks `a` makes the store write outside it (also `+=`, arena parameters; on `develop` too) | FIXED (D-N51, and D-N52 for a store right before `sys_exit`), in `develop` (`safety-audit.md`); built-ins that take a span of a region were tried and hold | none |
| Integer overflow in a function body wraps silently | OPEN, reproduced: `9223372036854775807 + 1` is negative in a proved build. DECIDED (D-N53, `overflow.md`): `i64` overflow stops the program; wrapping is written `wrapping_add/sub/mul` | step O1 of `overflow.md`, which also measures the cost |
| Traps 75 (all tasks wait) and 77 (`recv_val` with no value) are found only at run time | OPEN (`crash-proof-plan.md` 5) | 77 first |
| Recursion without `@depth` under `DIVERGE` overflowed the stack (`Segmentation fault`) | FIXED (D-P129) for Linux x86_64: in such a build a function on a call cycle tests the stack pointer and ends with trap 78; recursion pays up to about 25% (`fib`), other functions nothing | `aarch64`, wasm, Windows |
| A false `requires` in a `--shared` export ends the host process with code 63 instead of returning a status; `coro_resume` in a program without a `coro fn` crashes the front end | OPEN, found by the test column | fix both |
| `--shared`, `--allow-unverified` and `--dev` builds are not fully proved (`--shared` keeps run-time checks since 2027-01-02) | OPEN | obligations for exported functions |
| Data races and use after free | AUDITED 2027-01-02 (`safety-audit.md`): two bugs of one kind found and fixed (the row above); `drop`, lease, send, coroutines and threads held | FFI, `rux.vio`, task cancel, `aarch64` and Windows are not tried |

### Full coverage of memory safety and no-crash (added 2027-01-02)

The owner asked for the whole spec to be covered. `memory-safety-spec.md` lists every way memory can be misused, the
rule, and the status (first draft, from documents and part of the checker code, nothing run for it).

1. Test column: for each row, a program that breaks the rule and must be refused (or must trap). A row whose program is
   accepted is a hole: fix it before going on.
2. Close the open rows: the targets not yet audited (`aarch64`, wasm, Windows, macOS) and the two rows above. F2
   is closed on Linux x86_64 (D-P129), and C, E, F and T have their test programs too. L5 (a proved build dropped the capacity comparison after
   `move` and wrote out of bounds) is fixed (D-P128); M and L have their test programs (`rux/tests/rux/memspec_*`).
3. The same table for no-crash: division, overflow (D-N53, D-N55), traps 75 and 77, deadlock, deep recursion, libraries
   that are not proved.
4. Memory safety for embedded x86-64 assembly: the section below.

### Memory-safe embedded assembly (x86-64, added 2027-01-02)

Goal set by the owner: embedded assembly is as memory-safe as Rux itself. **Done means:** every rule Rux enforces has an
assembly counterpart or is listed as a gap, and each has a test that tries to break it. Design draft:
`asm-memory-safety.md` (nothing is implemented yet).

| Step | What | Gate |
|---|---|---|
| AS0 | A table: each row of `memory-safety-spec.md` (M, L, C, E, F, T) with its assembly counterpart, or marked as a gap | no row without an entry |
| AS1 | `asm fn`, basic integer instructions, rules A1 to A4, A10, A11, A14, `invariant` | per rule, a program that breaks it is refused |
| AS2 | Stack frame and saved pointers (A9, A15), `rep` (A5) | as AS1 |
| AS3 | Vector and SHA instructions (A6 to A8); `sha256_compress` and `chacha20_block` accepted unchanged | as AS1, and both kernels give the same output |
| AS4 | Calls (A12) | as AS1 |

Order: starts after the L5 hole is closed. AS0 and AS1 go to one `rul-lang` helper once the overflow step O4 is merged.

## Compiler speed (added 2027-01-02)

The owner's main aim is speed; a simpler compiler is a bonus. The gaps are measured in `perf-asm.md`: on `sha256`, `scan` and `hasher` hand-written assembly is 1.4 to 3.5 times as fast as Rux, and Rux is 4 to 14% behind `ftlc`. The `.rl` format and the opcodes stay. The kernels of assemblium (N9) add further measurements. Order (decided 2027-01-02): the safety gaps above come first, then:

| Step | What | Why here |
|---|---|---|
| S1 | Profile the code of `x64` on the three modules: where the extra instructions and the stack traffic come from | the next steps are chosen from numbers, not guesses |
| S2 | Merge the old and the new x86_64 code generators into one | so that every later improvement is written once |
| S3 | Better code: less spilling around calls, 16-byte classification, more values in registers, `rorx` and `andn` where the CPU has them | helps every program |
| S4 | Builtins: a mask of the matching bytes in 64 bytes, count trailing zeros | `scan`: about 44 to 32 ms in the core (measured on the assembly) |
| S5 | Vector types or builtins, SHA extensions (with a plain path), then loop vectorizing | the largest work; shares its design with N7 lanes |

Library work that needs no compiler change runs beside these: the tail read in `hasher.rux` (57 to 41 ms in a draft, still proved). An optimizing `aarch64` backend is a separate question for the owner, not in this plan.

## Port of assemblium (N9, added 2027-01-02)

The owner dropped the Linux functions (N6, too large) and asked to convert this app instead, to see which compiler upgrades bring Rux close to assembly speed: <https://github.com/abedelez/assemblium>. It is a web browser written in x86-64 NASM under the MIT licence; its licence notice stays with everything ported. From a first shallow clone at commit `67c98aa` (A0 checks it): about 270k lines, the biggest parts `js/vm`, `dom/css`, `js/es_std`, `render/layout`, `render/h264`. The speed figures in its README are not verified; we measure ourselves.

Method, for each kernel: write it in Rux (proved where the prover allows), run it and the original routine on the same input, require the same output, time both (one run at a time), and trace each part of the gap to something the compiler lacks. Each finding becomes a line under "Compiler speed". The port lives in `examples/assemblium/`. Read a routine before running it; run single routines through our own harness, not the project's scripts.

The whole app is far larger than any item so far, so it goes hot kernels first; each stage gives findings even if the later ones wait.

| Stage | What | Needs |
|---|---|---|
| A0 | Inventory: licence and sizes; the hot kernels with their files, routines, instructions used (SSE, AVX2, SHA), what they depend on, how to call each alone (`doc/design/assemblium.md`) | nothing |
| A1 | Hashes, checksums, ciphers; DEFLATE | A0 |
| A2 | PNG encode and decode | A1 |
| A3 | HTML and CSS tokenizers and parsers | A0; byte masks (S4) to come close |
| A4 | H.264 video decode | A0; vectors (S5) to come close |
| A5 | The JavaScript virtual machine, then the DOM, layout and the rest of the app | a plan of its own after A1 to A3 |

The inventory (`assemblium.md`) names integer vectors as the largest thing Rux lacks (inferred from the code; no kernel has been tried yet). The first A1 kernels (SHA-256, ChaCha20, `examples/assemblium/`) confirm it, against OpenSSL as the hand-written assembly: 256 MiB take 971 and 650 ms in Rux, 848 and 564 ms in C (`-O2`), 660 and 409 ms in scalar assembly, 187 and 89 ms with the SHA and vector instructions. So S5 moves before S2 (decided 2027-01-02). The original assemblium routines are timed next (approved by the owner: read first, single routines only, none of the project's scripts).

The safety gaps still come first.

## Order

In short (detail and diagram in `roadmap.md`): first the owner reviews and the waiting branches merge; then the rename of N7 runs alone; then wave 1 (front end queue starting with the unsound cases of `chore-plan.md` (B1 to B3) and then `try`; the other chores in parallel; the compiler's own proof, measuring, wasm and site, skill, test extensions, ISA design of lanes, `ArrowIPC`), wave 2 (front end speed, buffer parameters, register allocation, library results, channels on wasm, GPU groundwork), wave 3 (sqlite and libraries with several agents, more lanes, accelerator backends). N9 (the port of assemblium) was added on 2027-01-02 and runs beside the speed steps.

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
| D-R1 to D-R4, D-V1 to D-V4, D-AW1, D-AW2 | `arena`, lanes, `ArrowIPC` | `arena-arrow-lanes.md` 6 |
| D-G1 to D-G12 | GPU and accelerators | `gpu.md` 12 |
| package questions | manifest | `package-config.md` 5 and 6 |
| T8 | licence of the editor extension | `tooling-plan.md` |

Decisions already taken (U1 to U7 and the package decisions) are in `plan-history.md`.
