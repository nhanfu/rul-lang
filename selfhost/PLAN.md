# Self-hosting plan: all platforms, then remove Rust

Status: plan, not started beyond Phases 1–3 (Linux x86_64). Nothing here is committed.

## Decisions (confirmed)

- No line limit for rul-lang selfhost `.rul` files (confirmed by the user). The user will refactor the
  long files (`selfhost/vfy.rul`, `selfhost/x64.rul`) later.
- Targets: `X86_64Linux`, `AArch64Linux`, `AArch64Macos`, `X86_64Windows`. These match the Rust
  AOT targets in `src/aot.rs`.
- Shared libraries are in scope: `.so` (ELF ET_DYN), `.dylib` (Mach-O MH_DYLIB), `.dll` (PE
  export table), plus the generated C header. Format: RLFX v1 (`docs/rul_v1_1_v1_2_rfc.md`, section 5d).
- Runtime: written in Rul. Each backend lowers the system opcodes (`SysRead`, `SysWrite`,
  `SysOpenAt`, `SysClockGettime`, ...) to its own OS calls:
  - Linux: direct syscall instruction.
  - macOS: calls through libSystem (no raw `svc`).
  - Windows: calls through the import address table (kernel32, ws2_32).
  No hand-written machine-code blobs per OS. `rt/sys.S` is retired once the Linux backend
  covers its cases.
- CI: pushing a branch to GitHub is approved, to run `ubuntu-24.04-arm`, `macos-latest` and
  `windows-latest` runners. The branch name and commits are reported before each push.

## Scope (owner decision, 2026-12-18): compiler first

- The M9 gate covers the compiler only: front end (`.rul` parse, `.rl` pack), verifier, all backends (x86_64, AArch64, Mach-O, PE, shared libraries), runtime needed by compiled programs (sockets, channels, tasks, FFI), Tier 0 oracle used by `rul run`, the optimizer (`optimize`, `-O`), and the commands `check`, `build`, `run`.
- Moved OUT of the M9 gate to a separate "tools track" (runs after M9): WP-tools (inspect, graph, trace, autotune, decompile), WP-mcp (MCP server), WP-issue (report-issue), WP-bench (benchmarks), and the commands `link`, `new`, `version` of WP-cli. Their goldens and check scripts stay in the repo; their Rust source is not deleted by M9 until the tools track is decided (see "Open decision" below).
- Lint (`lint_program`) depends on decompile, so it moves to the tools track too.
- WP-tests converts only the tests that cover the compiler. Tests for tools move with them.
- Open decision for the owner: M9 deletes the compiler Rust only. The tool Rust (`src/mcp.rs`, `src/issue_report.rs`, `src/bin/rul_bench.rs`, the decompile part of `src/transpiler.rs`) is kept in a frozen crate until the tools track is done or dropped by a recorded decision. Confirm or change this before M9.

## Layers

1. **Platform-neutral front end** (`asm`, `vfy`, reader). Shared by all targets. Needs: f64
   arenas (`lane=f64x8`), `br_table`, `call_table`, `RegionMove`, `record`, float constants,
   and export metadata (RLFX). Golden outputs for `asm` and `vfy` do not depend on the target.
2. **Code generation per ISA.**
   - x86_64: `selfhost/x64.rul` (exists, Linux only; needs the same opcode coverage).
     **`selfhost/x64.rul` is canonical** (decision D5), now `selfhost/x64.rux`. The split parts and
     `gen.sh` were removed from the tree (history: `git show eb9743e:selfhost/archive/x64-parts/`).
   - AArch64: new A64 encoder and NEON lowering in Rul.
3. **Container writers per OS.**
   - ELF: exists for x86_64; add `e_machine = 183` for aarch64; add ET_DYN with dynamic
     symbols for `.so`.
   - Mach-O 64: load commands, libSystem binding, ad-hoc code signature (SHA-256 in Rul),
     MH_DYLIB for `.dylib`.
   - PE32+: headers, import directory (kernel32, ws2_32), `.reloc` for ASLR, export directory
     for `.dll`.
4. **Runtime lowering per OS** (inside the backends, see Decisions).
5. **Bootstrap across hosts.** Seeds are Linux ELF and cannot run on macOS or Windows. The
   Linux seed builds `asm`, `vfy`, `x64` (and later the aarch64, Mach-O and PE backends) as
   programs for each host. These programs only use file I/O, so they are cross-compiled.
6. **Shared-library header.** A C header generator in Rul, matching the Rust `generate_c_header`.

## Phases

- **M0 (done):** scope decisions above.
- **M1 (in progress, Linux x86_64):** Phase 2 (checks without Rust) and Phase 3 (clean
  bootstrap). Done, not committed. Check scripts compare against `selfhost/golden/`.
- **M2:** platform-neutral front end: f64 arenas, `br_table`, `call_table`, `RegionMove`,
  `record`, float constants. Source of truth: Rust `rul build` on the same program. Test each
  feature with a small program first (red, then green), then the corpus. Linux x86_64 only.
  - M2 gate status (checked by running the scripts at 5db0868):
    - `sh selfhost/bootstrap.sh`: `stage 2 == stage 3`.
    - `check_vfy.sh`: corpus same=88 diff=0 unsupported=0; mutants same=288 diff=0 unsupported=0.
      The `ffi_meta` section is verified (`4_ffi.rul`, `6_ffi.rul`); the 24 former
      `unsupported ffi_meta section` entries now match the Rust error text.
      Golden for the FFI error paths is limited to RUL50-45..50 and their mutants; aliasing, mode
      mismatch, arity, CallArg proof_idx and FfiInTaskWorker have no golden yet.
    - `check_x64.sh`: programs 163 same, 0 different, 13 unsupported (the `chan` and `ffi` directives,
      and some opcodes; these are M3 or M8 work, not M2 gate items).
    - `tests/m2-vfy/check_table.sh`: mutants same=51 diff=0 unsupported=0.
    - Gather in Func, RegionColumn maskx outside a Func, and RegionColumn footprint violation:
      `tests/m2-gather-rc/check.sh` gives same=30 diff=0 unsupported=0 on HEAD. Red on the verifier
      before the fix (9ba046f): same=3 diff=0 unsupported=27. Verdicts come from `gen.sh` (Rust oracle).
  - **Decision (owner): `optimize` (`-O`) byte parity is part of M2.** `selfhost/opt/check_opt.sh`
    at 5db0868: bytes same=204 diff=0; verifier on output accepted=204 rejected=0; semantics
    compared=183 different=0 skipped=21. The owner also decided `ffi_meta` verification is M2.
- **M3: DONE.** Linux x86_64 coverage of the same opcodes in `x64.rul`. Golden: `selfhost/golden/x64`.
  Programs that need FFI, sockets, channels, tasks or `c_export` stay as blockers until
  scheduled (see M8).
  - M3 status after the merge onto 7ed5d92 (branch m3-land; the numbers below are from the merged tree):
    `check_x64.sh` 249 same, 0 different, 22 unsupported (12 M8 blockers: ffi, chan, socket, task; and the 10 runs of `selfhost/tests/col/slices.rul`, opcode 0x48, which 7ed5d92 also leaves unsupported; RUL50-40 is now same);
    `check_vfy` corpus 219 same, mutants 690 same; `check_reader` 483 same; `check_asm` 238 same, 0 different.
    The arena programs run on the `c_*` engine of 7ed5d92; the RegionColumn path is in `5_colfunc.rul`.
    The branch-only numbers that follow are from before the merge.
  - M3 status (branch m3-x64-2, run on the worktree; base c01372f):
    - `sh selfhost/bootstrap.sh`: `stage 2 == stage 3`.
    - `check_x64.sh`: programs 167 same, 0 different, 12 unsupported (base: 163, 0, 13).
      The 12 are M8 blockers: `chan` (RUL50-41, -42, -44), `ffi` (RUL50-45..-50), opcode 0x79
      SysSocket (RUL50-38, -39), opcode 0x8D TaskSpawn (RUL50-43). Socket and task are not in the
      M3 scope list above, so they are M8 too.
    - RegionColumn (0x6A) and RegionColumnStore (0x6B): `RUL50-40` and `selfhost/tests/x64/colfunc_seq.rul`
      match the Rust output byte for byte (stdout, stderr, exit 0). The columnar Func is emitted by
      the columnar Func code in `selfhost/x64.rul` (the old `selfhost/x64/5_colfunc.rul` part is no longer in the tree);
      RUL50-40 is the only golden program that uses these opcodes.
    - Also fixed in this pass: i64 to f64 `Cast`, and f64 `Add`, `Sub`, `Mul`, `Div` in plain Funcs
      (`addsd` etc.). Before the fix a plain f64 add printed the bit pattern of an integer sum with exit 0;
      `f64_plain_add` and `f64_plain_ops` now match Rust.
    - Still `unsupported` in x64 (stop with an error, not wrong output): f64 min, max, abs, sqrt, floor,
      ceil, fma, compares and masks in a columnar Func, the max and min reductions, control flow in a
      columnar Func, and f64 compares or other f64 operations outside a columnar Func.
    - `check_vfy.sh`: corpus same=88 diff=0; mutants same=288 diff=0. The verifier is not changed.
    - `check_asm.sh selfhost/x64.rul`: same=1 diff=0 (asm golden rebuilt with the Rust oracle).
    - Not refreshed: the `reader/cases.txt` row for `asm/selfhost/x64.rl` (the Rust readerdump is not
      in this repo). `reader/cases.txt` already failed its manifest at c01372f.
- **M4:** AArch64 Linux: A64 encoder, NEON lowering, ELF `e_machine = 183`. Test on CI
  `ubuntu-24.04-arm`. Golden: behaviour only (stdout, stderr, exit code), not bytes.
- **M5:** AArch64 macOS: Mach-O writer, libSystem binding, ad-hoc code signature, and
  `.dylib`. Test on CI `macos-latest`.
- **M6:** Windows x64: PE32+ writer, import directory, `.reloc`, Win64 ABI (shadow space,
  XMM6–XMM15), `VirtualAlloc`, and `.dll` export. Test on CI `windows-latest`.
- **M7:** Shared libraries on Linux x86_64 and AArch64 (`.so`, RLFX v1, C header). Then macOS
  and Windows as M5 and M6 land.
- **M8 (next, after M3 DONE):** Remaining runtime features: sockets (epoll, kqueue, WSAPoll), channels,
  tasks, FFI (`ffi`, `FfiCall`, `FfiBuf`), and `c_export`. Required before Rust can be removed if the golden
  set uses them. The 12 x64 blockers at M3 close are the M8 work list:
  `chan` (RUL50-41, -42, -44), `ffi` (RUL50-45..-50), SysSocket 0x79 (RUL50-38, -39), TaskSpawn 0x8D (RUL50-43).
  Also unsupported in the verifier corpus: `ffi_meta` verification is done (M2), but FFI runtime is not.
- **W (WebAssembly backend, now in the main plan):** `selfhost/wasm/wasm.rul` (W1 scalar core, W2 I/O
  and regions) is done on branch `wasm-backend`. Remaining: full opcode coverage, the same golden
  comparison as the other targets, and a WASI or host ABI decision for every `Sys*` op. There is no Rust
  oracle for wasm bytes; behaviour is checked against `rul run` (Tier 0) and native stdout and exit code.

- **M8b (port ALL Rust to Rul, then M9 deletes it):** the goal is no Rust code left in the build,
  tools, or tests. Size (lines): non-test Rust 122,420 in 63 files; tests 70,411 (src/*_tests.rs) and
  5,667 (tests/*.rs). Work packages (WP) below are independent, each in its own directory under
  `selfhost/` and its own git worktree and branch. A package is done when its Rust source is no longer
  needed for its behaviour, and its tests are golden or check scripts in Rul.

  | WP | Rust source (lines) | Target in Rul |
  |---|---|---|
  | WP-verify | verifier.rs (10,717) | M2 rest: rule 13, opcodes 121/106/141 (in progress). `ffi_meta` is FFI, so M8 (see `selfhost/golden/vfy/UNSUPPORTED.md`) |
  | WP-x64 | aot.rs x86_64 part (24,351 shared) | M3 rest: arena, RegionColumn, remaining opcodes |
  | WP-arm | aot_aarch64.rs (18,668) | M4 AArch64 Linux |
  | WP-mac | aot_macos.rs (2,169) | M5 Mach-O + libSystem + code signature |
  | WP-win | aot_windows.rs (2,697), aot_windows_rt.rs (5,979) | M6 PE32+ and Win64 runtime |
  | WP-shared | linker.rs (2,261), aot shared-lib parts | M7 .so, .dylib, .dll, C header |
  | WP-runtime | ffi.rs, engine.rs (12,229), graph.rs, cas.rs | M8 sockets, channels, tasks, FFI |
  | WP-tier0 | engine.rs (Tier 0 interpreter part) | Tier 0 oracle used by `rul run` and tests |
  | WP-front | transpiler.rs (9,633), bytecode.rs (4,135) | `.rul` parse and `.rl` pack; asm/reader exist, finish gaps |
  | WP-opt | optimizer.rs (3,547) | `optimize`, `-O` |
  | WP-tools | inspect, decompile, graph, trace, autotune (lib.rs and bin parts) | developer CLI — **tools track, after M9** |
  | WP-cli | src/bin/rul.rs, lib.rs (5,644) | command dispatch: check, build, run, link, new, version |
  | WP-mcp | mcp.rs (3,233), mcp_catalog.rs, src/bin/rul_mcp.rs | MCP server — **tools track, after M9** |
  | WP-bench | src/bin/rul_bench.rs, perf harness | benchmarks (after the rest) — **tools track, after M9** |
  | WP-issue | issue_report.rs (4,366) | report-issue (network; use Rul net caps) — **tools track, after M9** |
  | WP-tests | src/*_tests.rs (70,411), tests/*.rs (5,667), kani_proofs.rs, fuzz_harness.rs | converted to golden or check scripts; each behaviour kept |
  | WP-wasm | (new) | wasm backend, W track above |

  Done when: no `.rs` file is needed by any build, run, or test script; `cargo` is not called anywhere;
  every `rul` command has a Rul implementation (or an explicit decision to drop it, recorded here); and
  every Rust test has a Rul golden or check equivalent.

  M8b status (track m8b-wp, checked on this commit; "not done" lists the Rust still needed):
  - WP-tier0: done for its check. `selfhost/tier0/check_tier0.sh`: 30 same, 0 different, exit 0. The
    golden set is the 26 programs of `selfhost/tests/wp-tier0` and the 4 file programs of
    `selfhost/tests/tier0` (files, files_ro, files_wo, files_nostdio: SysOpenAt, SysRead, SysWrite,
    SysClose, SysStat, SysClockGettime, each run in an empty directory). Sockets, channels, tasks, FFI
    and RegionColumn are unsupported in `tier0.rul` yet (Dec 18).
  - WP-cli: `selfhost/check_cli.sh`: 130 same, 0 different, 0 unsupported (Dec 18; `rul opt` is the alias of `optimize`; a .rul source is read like read_bounded_utf8: over 16 MiB `file X exceeds maximum size limit`, not UTF-8 `invalid UTF-8 in X: <Utf8Error>`, 16 cases). `rul link --json`
    is in Rul: the link tool (`selfhost/tools/link/link.rux`, Rux) writes the expected / actual texts of each LinkError after its report, and
    the driver prints the JSON of format_link_json_ok / format_check_json_err. Fixtures lib.rul +
    app.rul are two modules that link, shlib.rul a shared library, badffi.rul / badcap.rul fail
    verification. The verify diagnostics (diagnose_verify_with_ctx, RUL-E019..E064, E090, E093) are in
    `vfy --diag` (`selfhost/vfy/diag.txt`, `7_diag.rul`): `rul check` prints their hint and fix (and
    the JSON diagnostic), `rul link` wraps them as RUL-E066 / RUL-E088. They match the Rust `rul` on
    all 401 rejected mutant images (check, check --json, link, link --json). `link --shared -O` is in
    Rul. Assembler errors (RUL-E014..E017) are in Rul too: `asm.rul` prints the RulError::LineParse
    text of the Rust assembler (`ERR line N: msg`), a symbol error (`ERR sym: msg`) or `ERR empty`, and
    the driver (`cli/4_check_asm.rul`) adds the code, hint and fix of diagnose_rul_parse_error for `rul
    check` (text and JSON, stage "assemble"); `build` and `inspect` print the message alone. They match
    the Rust `rul` on 1321 assembler-error mutants of 153 corpus sources (check and check --json, 2642
    runs), on 1881 directive mutants (export/import, data seg, ffi, c_export, chan, local, br_table,
    call_table, default; 3762 runs), on 56 record, const and raw-section cases (112 runs) and on the 22
    asm cases of `golden/cli` (fixtures asmop, asmsym, asmdup, asmempty, asmconst, asmlane, asmdseg,
    asmffi, asmchan, asmbrt, asmcexp, asmrec, asmraw, asmcdata). Every directive prints the Rust
    message now, and the raw section directives (`const_data`, `link_meta`, `ffi_meta`,
    `export_meta` hex, with the "cannot mix" rules) are in Rul: a source that writes a section raw
    assembles to the same image, byte for byte, as the same source with export/import, ffi or
    c_export lines (40 corpus variants). Not ported: RUL-E018 (FmaOperandIndexOverflow, needs a node
    index above u16).
  - WP-tools: done for its sub-scope (inspect, graph, trace, autotune; owner decision of the M8b track).
    `selfhost/tools/check_tools.sh` (default: inspect graph trace autotune), exit 0: inspect 221 same,
    0 different; graph json, dot, mermaid 221 same each; trace 214 same, 0 different, 7 not ported;
    autotune 235 same, 0 different, 6 not ported (Dec 18, after the driver's Tier 2 search). Not ported
    in autotune: RegionColumn (RUL50-40, colfunc_seq), FfiCall (RUL50-46, -48, -50) in the Tier 0
    baseline, and w5x_grow_oob. Not ported in trace: RegionColumn (RUL50-40, colfunc_seq), FfiCall (RUL50-46, -48, -50),
    perf/c-vs-rul/main (Tier 2 trace) and w5x_grow_oob. trace goes through the driver
    (`selfhost/build/rul trace`): a structured program runs in the trace tool, whose f64 and large
    i64 values the driver formats (exit 5 and a dump); a columnar one runs in `tier2 --trace`. The goldens come from the Rust oracle only
    (`selfhost/golden/tools/regen.sh`, `regen_trace_autotune.sh`, which run `target/release/rul`).
    trace = `selfhost/tools/trace/trace.rux` (Rux; the Tier 0 functions of tier0.rux with the trace table, see its header).
    autotune goes through the driver (`selfhost/build/rul autotune`, `cli/8_sauto.rul`): the cost model is
    read first (malformed: the arenas load, then `invalid cost model: ...`); a structured program is
    verified, then runs in `selfhost/tools/autotune/autotune.rux` (Rux; the Tier 0 functions of tier0.rux with the autotune tail, see its header; the Tier 0 baseline, its errors, SysExit
    and the columnar refusal); a columnar one runs in the driver: the baseline is `tier2 --tier0`, each of the
    four candidates one `tier2 --interm` run checked against it, the telemetry is build_telemetry in f64
    and the winner the first best reward. Divergences: exec_ns is the time of the tier2 process (the Rust
    engine times its tile loop in process), so the measured numbers are larger; MultiCore runs on one core.
    With the cost model the output is the Rust output byte for byte (`tests/golden/autotune_cost_model/
    fixed.out`; `check_tools.sh autotune` also runs every timed image under the model). `rul autotune
    --mcp-output <file>` (internal) prints the WINNING_SCHEDULE .. OPTIMIZED_RUL part of the MCP tool.
    Test-only cost model (Rust oracle, `src/engine.rs` `autotune_schedule`): `RUL_TEST_COST_MODEL=Policy=ns,...`
    fixes the exec time of each policy, so the policy choice is deterministic. Unset: unchanged.
    Tests: `tests/cli_autotune_cost_model.rs`; golden `tests/golden/autotune_cost_model/fixed.out`
    (from `target/release/rul`). Before/after: the 218 autotune goldens (`golden/tools/autotune`, policy
    order for the timed ones) are 218 same with the variable unset on both the pre-change and the new oracle.
    NOT-GOLDENED (not compared by check_tools.sh), with the reason for each:
    - trace, 56 images: a tier0 opcode that the Rul Tier 0 lacks (`ERR unsupported opcode`). Reason: the
      opcodes are not in `tier0.rul` yet (WP-tier0 scope). Lifts when `tier0.rul` gains them.
    - trace, 47 images: `NOT PORTED`. Reason: arena data, f64 values, |value| > 2^53, or an error outside
      the ported set; the Rul tool does not port this value model.
    - trace, RUL50-37 (`.unstable`): the oracle reads the clock. Only NODE OPCODE LIVE KIND LEN are compared.
    - autotune, 35 timed runs (`.timed`): the timings and so the chosen policy depend on measured time.
      Compared: stderr, exit code, the candidate policies, the layout of every line and that the best
      line names a candidate with the best reward; under the cost model the ExecNs values and the winner.
    - `decompile` is done (Dec 18): `selfhost/tools/decompile` prints `program_to_rul` and, with
      `--compact`, `program_to_compact_rul` (default schedule, grouped func_region_effect lines, the
      use-count / inlining / `%slot =` planner and per-function labels). `check_tools.sh decompile`:
      plain 221 same, compact 221 same, 0 different, 0 not ported. `rul decompile [--compact|-c]` and
      `rul optimize --compact -o x.rul` run it through the driver.
    - `link` is done (Dec 20): `selfhost/tools/link/link.rux` (Rux) is the module linker of `rul link`; `link.rul`,
      `gen.py` and `parts/` are removed. `check_cli.sh` and `check_cli_rux.sh` 130 same, 0 different. Differential of
      the old and the new binary: 5908 single-image runs (the 1477 tracked `.rl` images in 4 argument modes) and
      1278 two-module runs (853 images that `vfy --module` accepts, paired): all 7186 agree on stdout, stderr and
      the exit code (135 pairs exit 0 with the old binary).
    - `opt` is done (Dec 20): `selfhost/opt/opt.rux` (Rux) is the optimizer of `rul optimize` and `rul opt`, with the
      lint report (`--lint`) and the JSON report (`--json`); `opt.rul`, `gen.py`, `gen_tables.py` and `parts/` are removed.
      The port keeps the names of the Rul functions (`opt::NAME`), the globals and scratch layout, and the messages.
      `check_opt.sh`: bytes same=225 diff=0, verifier accepted=225, semantics different=0 (216 compared, 9 skipped),
      json same=225, lint same=225. `check_mcp`: 150 same, 0 different (the same with the old binary). Summary:
      `nodes=8615 fg=1` (was 8851 fg=0). Differential of the old and the new binary over the 1477 tracked `.rl`
      images in three modes (plain, `--json`, `--lint`): 4431 runs, 4431 same, 0 different (stdout, stderr and
      exit code; `lint_ns` is wall-clock and is set to 0 on both sides, as check_opt.sh does).
    - Tier 2 (`engine.rs`, graph fused execution): not in this track (owner decision).
    - Lint report and JSON optimize report: WP-opt (`lint_program`, `src/optimizer.rs`), not here.
  - WP-opt: partly done. `selfhost/opt/check_opt.sh`: bytes same=222 diff=0, verifier accepted=221
    unsupported=1 rejected=0, semantics different=0, json report same=222 diff=0 fail=0, exit 0. The
    JSON report (`optimize --json`) is done: golden `selfhost/golden/opt/json` (222 cases from the
    Rust oracle, elapsed_ns removed; 62 with pooled>0, 26 with dead>0, 4 with sunk>0). Done later (see
    the `opt` entry above): `lint_program` (src/optimizer.rs, `lint_ssa_unit`). Advisor 5 calls `program_to_rul` and
    `program_to_compact_rul` (optimizer.rs:3247-3251); both now exist in Rul (selfhost/tools/decompile),
    so this is no longer blocked. lint_ns is wall-clock.
  - WP-tests, WP-issue: not started.
  - WP-bench: done (Dec 18). `selfhost/check_bench.sh`: 94 same, 0 different, 0 unsupported, exit 0
    (93 cases in `golden/bench`, from `target/release/rul-bench` by `golden/bench/regen.sh`, plus the
    port's own compile + exec-aot end to end). rul-bench is the `rul` driver built with `const BENCH = 1`
    (`cli/8_bench.rul`; bootstrap.sh makes `build/rul-bench`): version, inspect, trace (always synthetic
    data, no warning), decompile, verify, pack, compile (the Rul x86-64 backend; executable sizes and
    times are not compared) and exec-aot (fork + execv with its own PATH search like posix_spawnp, no
    shell; `{:.6e}` of the f64 result, exact, half to even). Errors are `Error: "<Debug of the message>"`.
    The default benchmark (no arguments, an unknown command or a command without its file) and `--fuzz`
    are rewritten in Rul on Nhân's decision (Dec 18): the Rust versions measure the Rust engine in one
    process, the Rul ones measure the Rul toolchain as processes, so their goldens are the port's own
    (`golden/bench/own`, `own_regen.sh`, times normalized by `ownnorm.sh`; check_bench runs them with
    RUL_BENCH_QUICK=1). The default benchmark (`cli/8_bdef.rul`) keeps the 6 sections and their data:
    Tier 0 / Tier 2 / x64 executable on the risk pipeline, the verifier on a 10,000-node chain, the
    telemetry vector, the ten suite10 pipelines (T0 == T1 == T2 == AOT), Horner-50 and Ln/Exp; the totals
    match the Rust run (1.166667e13, 3.785336e7, 2.202161542e6). `--fuzz` (`cli/8_fuzz.rul`) parses its
    flags exactly as Rust (the 15 error cases are oracle goldens), then runs SplitMix64 adversarial
    mutations (rl bytes, rul text, link and FFI metadata, the graph hash fixed up) through vfy, x64 and
    a64, and differential columnar (T0 == T1 == T2 == x64, .rul round trip) and structured (tier0 == x64,
    a64 ELF64) cases; defaults 3,000 iterations and 100 + 100 cases (~15 s) instead of 50,000 and 250 +
    250. 4 seeds x (20,000 iterations, 300 + 300 cases) found no failure. Not ported: a .rul source
    over 16 MiB (rul-bench reads its first 16 MiB). Divergences: the Debug escape covers ASCII and C1
    controls, U+AD, U+300..36F, U+200B..200F, U+2028..202E, U+2060..2064 and U+FEFF only; the oracle's
    `compile` leaves a `<out>_aot_tmp` file next to a directory target, the port does not; `cp`, `chmod`
    and the scratch cleanup run from PATH.
  - WP-mcp: done (track m8b-mcp). `selfhost/mcp/check_mcp.sh`: 150 same, 0 different, exit 0 (goldens from
    the Rust oracle, `selfhost/golden/mcp`, `golden/mcp-ws`, `golden/mcp-issue`). Done: stdio envelope, the list methods, `tools/call`,
    `resources/read`, `prompts/get`, D-2 path confinement, T1-T6, T7 `rul_test_differential` (driver `rul run --mcp-diff`), T8 `rul_autotune_schedule`,
    T9 `rul_compile_standalone` (driver `rul build --mcp-output`; `.dll` output refused), T10 `rul_trace`,
    T11, T12 `rul_report_issue` (the sibling `report_issue --mcp-stdin`, stub `gh` in the tests).
    D-1 (process spawn) works through `fork()` + `execvp()` (FFI), as `report-issue` already does.
    Decisions and divergences: `selfhost/design/mcp.md` sections 8, 9, 12.

- **Unfinished-run audit (branch final-pr3, base 04f4f04; P0 of the final run):**
  | Run | Branch @ commit | Commits not in final-pr3 | Worktree | State |
  |---|---|---|---|---|
  | M4 AArch64 | m4-track @ 8c440c1 | 0 | removed | all in final-pr3 |
  | WP-issue | wp-issue2 @ d953275 | 4 (f5f2934..d953275) | rul-wt/issue2 kept | NOT merged; P5 — **tools track, after M9** |
  | WP-opt | wp-opt2 @ b18a83e | 0 | rul-wt/opt2 kept | in final-pr3; worktree has uncommitted changes |
  | M8 runtime | m8-runtime @ b59d2f5 | 7 (a5219b8..b59d2f5) | rul-wt/m8 kept | NOT merged; P3 |
  | WP-tools | wp-tools / m8b-wp @ 97beb2e | 0 | removed | in final-pr3 — **tools track, after M9** |
  | M6 Windows | m56-platforms @ 6a839bc | 4 (fd05c9d, d0377f5, 1bdb0e3, 6a839bc) | rul-wt/m56 kept | NOT merged; P2 |
  | WP-mcp | m8b-mcp @ 1ca230a | 0 | rul-wt/m8b-mcp kept | in final-pr3; worktree has 6 uncommitted paths — **tools track, after M9** |
  | M7 shared | m7-shared | 12 | rul-wt/m7 | not touched (another agent) |

  Worktrees removed (all commits reachable from final-pr3 and no uncommitted changes): arm, ci, cli,
  m3, m3-land, m4, m8b, mcp, merge-origin, pr3, tier0, tools, verify, wasm2. Kept: final, issue
  (dirty), issue2, m56, m7, m8, m8b-mcp (dirty), opt (dirty), opt2 (dirty), x64b (dirty). Branches
  are not deleted.
- **Final run status (branch final-pr3; work order P0-P11):**
  | Item | State | Commits | Evidence and what is missing |
  |---|---|---|---|
  | P0 hygiene | DONE | d7c29d0 | D2 and D5 applied; audit recorded above |
  | P1 M4 AArch64 | PARTIAL | (no change) | Structure: 12/12 rows OK. Execution: PENDING-CI (ubuntu-24.04-arm). NOT done: NEON columnar lowering (`v*.2d`, `fmla`, Ln/Exp, ReduceSum); the scalar backend has none |
  | P2 M6 Windows | PENDING-CI (structure DONE) | 'selfhost: M6 PE32+ writer ...' (this branch, m6-pe) | `check_windows.sh` 12 of 12 structure OK (imports, sections, dirs, reloc, entry = oracle summaries). `check_windows_regions.sh` 2 of 2 OK. Execution needs `windows-latest` (`windows_run_ci.sh`): stdout, stderr, exit code vs golden/aarch64/out. Not done: `.dll` export (M7), SysRead/OpenAt/Stat/Clock/Close, columnar RCOL, channels, tasks, sockets, FFI on Windows; XMM6-15 save is not needed (the entry never returns) |
  | P3 M8 | DONE for the gate | de91b38 | m8-runtime merged (sockets, channels, tasks, FFI). `x64` 271 same, 0 different, 0 unsupported (was 249 / 22). `check_m8` 26 same. RUL50-40 is in the 271 |
  | P4 WP-mcp | DONE | (Dec 18) | `check_mcp` 150 same, 0 different. Done: T1-T12, D-2 confinement. D-1: spawn through FFI fork/execvp (as report-issue) |
  | P5 WP-issue | DONE | ea4c205, ca06381, d05fa6c, (Dec 18) | `check_issue` (no Rust) 315 same, 0 different, 0 unsupported, also `VIA_RUL=1`. `git`, `gh`, the Rul driver and the selfhost `asm` run with `fork()` + `execvp()` (FFI, no shell, decision D-1); a stub `gh` in the check (`golden/issue/gh_stub.sh`, `@GH=` modes, `@ORIGIN=` fixtures). Redaction, origin parsing, duplicate list JSON, preview, submit, `--file` (graph hash, `program_to_rul`) and the upstream triage (`rul check --json`, `--module`/`--shared`, `link_meta` errors, redacted diagnostics) are ported |
  | P6 WP-decompile | DONE | 5dac847, (Dec 18) | `check_tools.sh decompile`: plain 221 same, compact 221 same, 0 different, 0 not ported |
  | P7 WP-opt lint | DONE (Dec 20) | this branch (opt-rux) | `opt --lint` is in `selfhost/opt/opt.rux`; `check_opt.sh` lint report same=225 diff=0 |
  | P8 WP-tier2 | NOT STARTED | - | Depends on P3 tasks and channels, which now exist. Not started in this run |
  | P9 WP-wasm | DONE for the corpus | 47720d1 | `check_wasm` (no Rust) 50 same, 0 different, 0 not ported. Missing: SysStat (0x76), f64 and columnar opcodes, channels, tasks, sockets, FFI. No oracle for wasm bytes |
  | P10 WP-verify, WP-cli | PARTIAL | 5a99548 | verifier: `check_vfy` mutants 693 same, 0 diff (was 692 + 1 unsupported). Rule 13 and opcodes 121/106/141: not covered by any golden here. CLI: 13 of 46 cases ported (`check_cli`). `new` needs a directory-create opcode (none). `link` is the linker, WP-shared (M7), out of scope |
  | P11 WP-bench, WP-tests | WP-bench DONE (Dec 18), the default benchmark and `--fuzz` rewritten in Rul; WP-tests NOT STARTED | - | `check_bench` 94 same, 0 different, 0 unsupported. 37 `src/*_tests.rs` and 19 `tests/*.rs` remain |
  | D1 CI | DONE as a file | (not pushed) | `selfhost/ci_final.yml.txt`: the x86-build job without the Rust install and `cargo build` steps. The workflow file itself is not pushed (token scope) |
  | M9 | NOT READY | - | P2 structure is green; blocked by the Windows execution run (PENDING-CI) and the open items above |

  CI runs still needed (owner): macOS (`macos-latest`, `selfhost/macos_run_ci.sh`), Windows
  (`windows-latest`, `selfhost/windows_run_ci.sh`; needs P2 first), ARM (`ubuntu-24.04-arm`,
  `selfhost/aarch64_ci_run.sh`, 12 behaviour rows).

- **M9:** Remove Rust (only after every M8b work package is done): `src/`, `Cargo.toml`, `Cargo.lock`, `tests/*.rs`. Replace
  `.github/workflows/ci.yml` and `release.yml` (cargo-based today) with a selfhost pipeline
  first. `selfhost/golden/regen.sh` may keep using the Rust binary as a one-off tool; delete it
  with the rest once the golden set is frozen. Deletion needs a separate, explicit confirmation.

## Test rules

- Every bug or missing feature: a failing test first, then the fix.
- Start with small inputs, then the corpus. No benchmarks until M9 passes.
- Golden comparison for each target is behavioural (stdout, stderr, exit code). Byte
  comparison is kept only for the target-neutral `asm` and `vfy` outputs.
- Each target counts as done only when its CI job runs the bootstrap and the check scripts
  without Rust on PATH.

## Open risks

- Resolved for M2: the arena golden runs pass a data file as argv[1]. `selfhost/golden/x64/cases.txt`
  rows for arena programs carry it (e.g. `bench/rul50/ref/RUL50-01.rul 1 0 arena/a8.bin`), and no row
  exits 64 (exit codes present: 0, 63, 70-72, 74-76). Evidence: RUL50-01 built by Rul, run with no
  argument, exits 64 with no output; run with `arena/a8.bin`, exits 0 and stdout equals the golden.
  `check_x64.sh` reports 0 different.
- Reduction order for f64 sums must match the Rust AOT bit for bit, or the comparison must
  define a tolerance explicitly.
- `selfhost/x64.rul` is about 5800 lines and is the only x86_64 source (D5). Splitting it is optional
  and must keep `check_x64.sh` at 0 different.
- Mach-O code signature and PE import tables are the largest unknowns. Read `src/aot_macos.rs`
  and `src/aot_windows.rs` before estimating M5 and M6.
