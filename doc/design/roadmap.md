# Roadmap: order, parallel work, agents, open decisions of N1 to N8

Moved out of `doc/design/master-plan.md` (its sections 8 and 9) on 2026-12-28, without change of text. Section numbers below are those of `master-plan.md` before it was cut down on 2026-12-28, so that older references ("master plan, section 2.4") still point to the right text here. Sections that moved elsewhere: 1.1 is `cost-t6.md`, 3 is `gates.md`, 8 and 9 are `roadmap.md`, and 1.2, 1.3, 1.4, 2, 4, 6, 7 are `plan-history.md`.
Index: `master-plan.md`.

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
7. (Dropped by the owner on 2027-01-02, see `master-plan.md` N9.) **N6 L1 to L5 (Linux kernel functions, one at a time: CRC first, then lz4 or zlib from N4).** Needs a freestanding mode, buffer parameters (D-RA2), relocatable `.o` output and the kernel's calling rules; a no-OS backend only when a chosen piece needs it. L0 (reading and choosing) can come at any time.

Existing items keep their place: the decision on code 78 and `@bound` (crash-proof plan), P2 (`mem <N>`), the package phases 2 and 3. N5 does not depend on them. N3 B3 overlaps with crash-proof P4 (the table of what is proved) and should be done together.

### 8.2 Decisions for the owner

| Nr | Question | Recommendation | Document |
|---|---|---|---|
| D-C1 | Do the measuring (N3 A) and the compiler's own proof (N3 B) now, before the rest of the refactor? | yes; the speed work (N3 C) after the items now open | compiler-perf-safety.md, 7 |
| D-S1 | Where the site lives | GitHub Pages of `nhanfu/rul-lang` first; `rul-lang.org` keeps the old Rul page until the new one is ready | rux-site.md, 6 |
| D-S2 | Playground in the browser | first version: demos built ahead of time (as blood-lang.org); compile in the browser after W7 | rux-site.md, 6 |
| D-RA1, D-RA2 | First source language of rux-anything; buffer parameters for `@c_export` | C; yes, add buffer parameters (sqlite cannot be ported one function at a time without them) | rux-anything.md, 6 |
| E10 to E15 | `try` syntax, error codes or error sets, one result type, `errdefer`, proved-fit forms, `try` in `main` | `try f(..)`; negative codes, the possible errors stated as an `ensures`; reuse `SysResult`; no `errdefer` yet (a live linear value at a `try` is refused); add `push_fit` forms; no `try` in `main` | error-handling.md, 12.4 |
| D-C2 to D-C5 | golden bytes of `x64` change with register allocation; threshold for "optimized"; machine for numbers; an input too large for the compiler | accept, gates compare behaviour plus fuzz between Tier 0 and native; 1.5x C at the median, 2x per opcode; the owner's Linux machine; an error and exit 1 | compiler-perf-safety.md, 7 |
| D-O1 to D-O5 | pilot, machine and agent count, scope in sqlite, timing, where ported code lives | zlib; half the cores for agents and 2 for measuring; hot units first; after N3 C2; a separate repository per target project | rewrite-oss.md, 5 |
| D-O7 | peak-speed GPU target | kernels (CUTLASS GEMM, FlashAttention, Marlin) rather than whole serving engines (vLLM, TensorRT-LLM, SGLang), which are mostly Python and batch scheduling around those kernels | rewrite-oss.md, 5 |
| D-O6 | which C/C++ libraries after sqlite | xxHash and BLAKE3 first, then zstd, simdjson, libpng and libjpeg-turbo, GEMM, FFT, RE2, ggml (needs the GPU backends) | rewrite-oss.md, 5 and 6 |
| D-L1 to D-L6 | first kernel piece, module or static link, kernel version, licence of ported code, upstream, atomics and interrupts | CRC; a `.ko` module first; one LTS version pinned; GPL-2.0 for ported code in a separate repository; experiment only, no upstream for now; design atomics and interrupts only when a piece needs them | linux-migrate.md, 7 |
| D-R1 to D-R4, D-V1 to D-V4, D-AW1, D-AW2 | name of the string library; when `region` becomes an error; opcode names in `.rul`; the old v0.4 arena opcodes; vector width; integer overflow on narrow lanes; first lane types; `f16`; scope and name of `ArrowIPC` | `TextPool<T>`; right after the rename; `Arena*` names, same opcode numbers; keep reading old images; fixed 64-byte vectors; proved no overflow plus explicit `wrapping_`/`sat_` operations; `i64`, `i32`, `f32` first; `f16` as storage first; version 1 as in the document, module `arrow` | arena-arrow-lanes.md, 6 |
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
    P1["N3 B1, B2: ruxc --report-all, table"] --> P3["N3 B3: fix obligations<br/>x4 agents, one per tool"]:::multi --> P4["N3 B4: rux.rux, kernel capacity"]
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
| N3 B1, B2 report of unproved obligations | parallel | 1 | | merges done | edits to `rux/bootstrap.sh` (ruxc) |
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
| N2 B2 buffer parameters | front end queue, then backend queue | 1 | | D-RA2 | front end and backend items |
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

### 9.5 Chores (2026-12-28)

Open bugs and leftovers are in `chore-plan.md`; its section 8 gives the lanes and the agent counts, and follows 9.1 and 9.4. They start after the rename of N7 has merged. In the front end queue the unsound cases (B1, B2, B3) come before N5 Q9a (`try`); the library, gate, CI and document lanes run in parallel with wave 1.

