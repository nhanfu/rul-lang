# Tests of the self-hosted toolchain

The Rust toolchain was removed on Dec 19, 2026 (`src/`, `tests/*.rs`, `Cargo.toml`, `Cargo.lock`).
Its whole test suite lives on as goldens recorded from the last Rust build (rul 1.3.1), and every check
below runs with `selfhost/build` only (`sh selfhost/bootstrap.sh` first). CI: `.github/workflows/ci.yml`.

| Check | What it compares | Result at the removal |
|---|---|---|
| `golden/cap/cap.py check -j 4` | every program, image and executable run of the 56 Rust test files (src/*_tests.rs, tests/*.rs), captured while they ran: `rul check --json`, then `rul build` and the binary on the recorded arguments, stdin, data and files | 44,020 same, 0 different, 0 unsupported, 1 red, 1 not compared |
| `golden/cap/cli.py check -j 4` | the command-line runs of tests/cli_*.rs, tests/desktop_host_v12.rs, tests/mcp_stdio_v10.rs (stdout, stderr, exit code, files written; native outputs by kind) | 111 same, 0 different, 10 unsupported, 1 red, 11 not compared |
| `check_shared.sh` | x86_64 `.so`: the C hosts of src/v11_rlfx_shared_lib_tests.rs (dlopen, link, traps, dlclose reclamation, 16-thread pool) | 6 of 6 ok |
| `check_conv.py` | the string-literal programs of the Rust tests (`tests/conv`) | 528 same, 0 different |
| `tier0/check_tier0.sh` | the Tier 0 interpreter, including columnar Funcs (`tests/tier0/col_*.rul`) | 38 same |
| the other `check_*.sh` | see "Gate and existing coverage" below | 0 different |

Regenerating a golden needs a Rust `rul` 1.3.1 binary from outside this repository (`RUL_ORACLE=...` for
`cap.py`/`cli.py regen`, `RUL=...` for the `regen.sh` scripts). The goldens are frozen otherwise.

Known gaps (each shows as unsupported or red, never as a silent difference):

- `rul build --shared` for aarch64, aarch64-macos and x86_64-windows (`.so` for ARM, `.dylib`, `.dll`):
  refused with exit 2 (cli: cli_shared_lib_v11/006-010, desktop_host_v12/005-007).
- `rul build --target x86_64-windows` of a columnar arena program: refused (cli_aarch64_v10/005, 006).
- Columnar Funcs are compiled to scalar SSE2 code with the Rust result bits; the build summary therefore
  says `SIMD=false, AVX2=false` (red cli_exit_v07/008).
- The red row of golden/cap and the list of not-compared runs: `golden/cap/red.txt`, `nondet` in the packs.
- AArch64, macOS and Windows execution runs only on CI runners (`selfhost.yml`).

The rest of this file is the record of the first conversion (P11, before the capture of golden/cap); the
paths `src/...` and `tests/....rs` name the Rust files that were deleted.

## P11 WP-tests: conversion record of the Rust test files

Scope (owner decision, PLAN.md): only tests that cover the compiler (front end, verifier, all
backends, runtime for compiled programs, Tier 0, optimizer, check/build/run). Tests for tools
(inspect, graph, trace, autotune, decompile, mcp, issue, bench) stay in place and are out of scope.

## Method

- Programs: every complete Rul program that a Rust test file embeds as a string literal
  (`cap` header and a `node` or `output` line, no `{`/`}` format placeholders) is copied to
  `selfhost/tests/conv/<test file stem>/<stem>_NNN.rul` by `selfhost/tests/conv/extract.py`.
  Programs built at run time (`format!` templates, builder functions, parameter sweeps) are
  not copied; each such file is marked partial or not converted below.
- Expected results come only from the Rust oracle (`target/release/rul`), written by
  `selfhost/golden/conv/make_cases.py`:
  `cases.txt` (verdict of `rul check`; exit code and stdout/stderr of the `rul build` binary
  run with empty stdin) and `red_cases.txt` (divergences, with the reason, from `red.txt`).
- Gate: `selfhost/check_conv.py` runs the same programs through `asm`, `vfy` and `x64` (no Rust)
  and compares verdict, exit code, stdout and stderr. It is part of the gate for each commit.
- A divergence is recorded red first (`red.txt`), not in `cases.txt`, so the gate stays green
  until the Rul side is fixed. `python3 -I selfhost/check_conv.py --red` shows each red row.
- Not converted: test assertions that are not about program results (timing, ulimit, fuzz
  generators, Rust-side API invariants). They are listed with the reason in the rows below.

Counts so far (batches 1-8): 483 programs green, 47 unsupported by the Rul toolchain (gate:
`conv: 483 same, 0 different, 47 unsupported`); 0 red (`red.txt` has no rows); 5 non-deterministic
(`nondet.txt`), not compared.

## Fixes made during P11 (each with its commit)

- Verifier export message (selfhost/vfy/4_export.rul `vf::e_exp`): prints `InvalidExportMetadata { reason: "..." }`
  without func_id, the Rust variant's shape; the unused `N_EXP` message was removed from msgs.txt. Batch 4.
- x64 `RegionMove` (selfhost/x64.rul `cg::g_rmove`): zeroed the source base, so a later `RegionNew`
  on that slot wrote to address 0 (SIGSEGV). Now base and max are swapped and the source length
  is 0. Converted programs 005 and 033 of v06_ownership_tests were red and are green.
- Verifier `UnknownFfiImport` text (selfhost/vfy/msgs.txt): the text ended with `(`, which
  `e_n1` adds too, so the message was `UnknownFfiImport((1)`. Now `UnknownFfiImport(1)`.
- Verifier channel link checks (selfhost/vfy/4_scan.rul `vf::scan_link`): an exported chan was
  always rejected, and an imported chan was always rejected with the wrong error. Now: presence
  check (`export/import chan references non-existent channel slot`), duplicate import check, and
  `cannot export an imported channel slot`, as in src/verifier.rs. A program whose imports are
  unresolved reports `UnresolvedImport` as Rust does.
- Verifier arena versions across If/Else/End (v06_ownership 020, 021, 028, 029): control frames
  keep the arena versions at entry (F_AE) and at the first exit (F_AX), as Rust's entry and exit
  roots. Else restores the entry versions; End joins the branch exits and reports the lowest arena
  that differs (`StaleOrConsumedToken`). Loop frames keep their own check (`loop_inv`), unchanged.
- `vf::scan_link` (selfhost/vfy.rul): `%imc` shared slot 0 with the loop index `%e`, so an exported
  chan after another export was rejected as an imported chan (v09_ffi_format 042). The mask has
  its own slot now. Its run is still unsupported in x64 (FFI, M8).
- asm (selfhost/asm.rul `dir_chan`): channel slot > 63 and capacity > 65536 are parse-level
  errors no more; vfy reports `InvalidChanDecl` for them as Rust does (v08_chan 002, 005).
- x64 channel values (v08_chan 035, 039, 041): the runtime (selfhost/rt/sys.S) clears CLV and CLL on
  entry to the receive routines (0 on EAGAIN and closed), a region send that succeeds zeroes the
  source length (A7 names its cell), and x64.rul stores the region receive status before it loads
  the received length.

## Shared-library mode (explicit)

The mode is given by the command, as in the Rust oracle: `rul check --shared` and `rul build --shared`
are `vfy --shared` and `x64 --shared` here, and `rulc --shared prog.rul out` passes the flag to both.
Without the flag the image is a program (Executable): the entry rules apply (arity 0, non-void return,
output is the entry) even when an export table is present, and the backend writes ET_EXEC. With the flag
the image must carry an export table (vfy rejects it otherwise) and the entry rules are skipped; x64 writes
ET_DYN. The mode is never inferred from the export table.

## Open red items (not in the gate, see red.txt and red_cases.txt)

- None. The task programs 027, 032 and 037 (v08_task_epoll) were red (x64 binary exit 75) and are green.

## Tasks (selfhost/rt/sys.S, the tasks section; x64.rul `g_spawn`, `g_join`)

- A task is a coroutine on the one OS thread: its own native stack (8 MiB) and its own runtime block (a
  copy of the spawner's block, with fresh buffers for every declared region, depth and stack budget at zero).
  Regions are per task, as the Rust worker block is.
- TaskSpawn runs the worker at once (eager) until it finishes or waits. A blocking channel operation (a send to
  a full channel, a receive from an empty one) and a TaskJoin of a running task wait: they switch to the next
  running task (round robin) and retry. A non-blocking operation that fails (EAGAIN) yields too, so polling
  loops let the others run.
- Handles are `gen << 16 | slot` (gen starts at 1 and advances at each join); TaskJoin gives -3 (ESRCH) for a
  stale or unknown handle and -35 (EDEADLK) for a self join. 64 workers can be live at once (-11 otherwise).
- When every task waits and 4M waits pass without progress, the process exits with 75 (Rust threads would hang).
- Region channel lengths: the channel stores bytes (the element count times the element size, 8 for i64 and
  f64); the codegen converts the received byte count back to elements.

## Gate and existing coverage (before P11)

| Check | Covers (existing goldens) |
|---|---|
| `check_x64.sh` | x64 backend: `selfhost/tests/x64`, `m3-x64`, `col`, and `perf`/`bench`/`examples` (291 runs) |
| `check_m8.sh` | runtime: sockets, channels, tasks, FFI (`selfhost/golden/m8`, 26 runs) |
| `tier0/check_tier0.sh` | Tier 0 interpreter (26 programs `selfhost/tests/wp-tier0`) |
| `check_vfy.sh` | verifier: 220 corpus images + 693 mutants (verdicts of `rul check`) |
| `opt/check_opt.sh` | optimizer: 225 output images byte-exact, semantics, `optimize --json` |
| `check_asm.sh` | assembler (not in gate): byte-exact `.rl` of the repo `.rul` corpus |
| `check_cli.sh` | dispatcher (not in gate): 130 CLI cases (`golden/cli/cases.txt`, all ported) |
| `check_bench.sh` | rul-bench (not in gate): 93 cases (`golden/bench/cases.txt`: 87 against the Rust oracle, 6 against the port's own goldens in `golden/bench/own`: the default benchmark and `--fuzz`) and the port's own compile + exec-aot |
| `check_rlerr.sh` | dispatcher `.rl` format errors (not in gate): `rul check`, `check --json`, `inspect` on the 148 images `golden/reader` rejects (`golden/rlerr.txt`) |
| `check_aarch64.sh` | AArch64 structure only; execution is PENDING-CI |
| `check_windows.sh`, `check_macos.sh`, `check_m7.sh` | structure only; not in gate |
| `check_win_entry.py` | PE entry: r15 (runtime base) is set before the program body is called (objdump; run per image by `check_windows.sh`); a program without a runtime block used a body with `[r15+...]` and faulted (exit 139 on windows-latest) |
| `check_win_argc.sh` | PE argv: structure (`check_win_argc.py`, objdump) runs anywhere; exit codes 40/42/43 with 0/2/3 arguments run under Windows or wine, else PENDING-CI |

## Per-file record

Status: **converted** (all extractable programs green or red-recorded), **partial** (some
programs converted; the rest has a reason), **not converted** (reason given),
**out of scope** (tools track; left in place), **queued** (batch not yet run).

| # | Test file | Scope | Behaviour | Covered by (existing) | Status | Reason / notes |
|---|---|---|---|---|---|---|
| 1 | src/v06_ownership_tests.rs | compiler (verifier, x64) | region typestate, frame rule, arena versions, RegionMove/Drop, Tier 0 == AOT | check_vfy (corpus), check_x64 (partial) | partial, batch 1 | 37 programs extracted, all green (verdict, and exit and output where Rust builds). 020, 021, 028, 029 (arena versions at If/Else/End) were red and are green after the verifier join fix. 005 and 033 were red (x64 SIGSEGV from RegionMove zeroing the source base) and are green after the fix in x64.rul. Not converted: 3 `format!` programs (lines 133, 183, 1649), the `static_cost` and round-trip asserts (not program results), temp-dir paths |
| 2 | src/v12_optimizer_bulk_tests.rs | compiler (optimizer, verifier, x64) | const pooling, DCE, remap, invalid input rejection, bulk u8 copy, branch fusion, loop bound | check_opt (222 images), check_x64 | partial, batch 1 | 13 literal programs: 13 green. 003 (entry arity under an export table) was red and is green now: the mode is explicit (see below). 006-008 (ConstF64 in scalar code, dead f64-to-int Cast trap) were unsupported and are green now. 006-008 are unsupported: `ConstF64` in scalar code (the x64 scalar path has none), and a Rust run would trap with exit 73 on the dead float-to-int `Cast`, which the Rul backend does not implement either. Enabling `ConstF64` alone gave exit 0 (a silent miscompile), so it was not kept. Not converted: parameterised bulk/loop programs built with `format!` and the timing/benchmark asserts |
| 3 | src/tc_core3_tests.rs | compiler (front end, x64, Tier 0) | fn table, arity 0..4, call depth guard, Brainf*ck, exit suite, stack budget under ulimit | check_x64 (perf/v0_5_exit: brainfuck, fib, quicksort, sha256, sieve), check_tier0 | partial, batch 1 | 15 literal programs converted and green. Not converted: 64 `format!` templates (function-table and layout rejection cases built in Rust); the ulimit 64 stack check (host-dependent, not a program result) |
| 4 | src/v13_intloop_tests.rs | compiler (AOT fast path) | counted map loop fast path, results equal Tier 0 over lengths, trap parity | none | not converted, batch 8 | 0 literal programs: 18 `format!` templates generate the loop programs. Programs come from a Rust builder (`Shape`, `Body`, `Case`) over 2 x 3 x 4 x 18 parameters; the builder is not ported. The fast-path detection itself is a Rust AOT detail with no Rul equivalent |
| 5 | src/v06_data_dispatch_tests.rs | compiler (.rl format, const data, BrTable, CallIndirect, verifier) | .rl section codec, CAS, const data segments, dense BrTable, CallIndirect DoS checks | none | not converted, batch 8 | 0 literal programs: 64 `format!` templates (28 `cap` lines are inside templates). 0 literal programs; 64 `format!` templates with `{sel}`-style parameters (BrTable selectors, index bounds) and the `.rl` byte-level codec/CAS asserts (hash and section layout, not a program result) |
| 6 | src/compact_rul_tests.rs | compiler front end (compact syntax) + decompile | compact shorthand desugaring, lossless round-trip, Tier 0 == AOT | check_conv (golden/conv, batch 4) | partial, batch 4 | 40 programs: 39 green, 1 unsupported (vfy opcode 144). 012 (entry arity) and 022 (ET_DYN) were red and are green now: the mode is explicit (see below).. Decompile part is out (WP-tools). |
| 7 | src/tc_core4_tests.rs | compiler (x64, verifier) | 500+ program differential torture, keep-in-rax window, spilled frames, stack budget | none | not converted, batch 8 | 0 literal programs: 87 `format!` generators make the 500+ program torture suite. 87 `format!` generators; the torture suite needs a generator port |
| 8 | src/v06_linker_tests.rs | link (verifier part in scope) | link_meta codec, verify_module, multi-module relocation | check_conv (golden/conv, batch 4) | partial, batch 4 | 22 literal programs, all green. Link-only parts outside the owner's list are not converted. |
| 9 | src/v06_stdlib_tests.rs | compiler (stdlib under verifier and runtime) | stdlib vec and str_buf modules, exit programs linked | check_x64 (partial), check_conv (golden/conv, batch 5) | partial, batch 5 | 4 programs, all green. |
| 10 | src/v07_columnar_bridge_tests.rs | compiler (verifier, AOT AVX2) | RegionColumn bridge, Tier 0 == AOT AVX2, boolmask page boundary | check_x64 (col), check_vfy | partial, batch 3 | 28 programs: 23 green, 5 unsupported in x64 (opcodes 0x1B, 0x28, 0x0F; 002 and 023 refuse with no message). 021 and 022 were red (RegionColumn kernel length outside the region did not trap); the x64 columnar driver now checks the length against every column region and traps with 71 (`col_bchk`). Not converted: 88 `format!` programs (the AVX2 parameter sweeps) and the Tier 0 comparison, which has no Rul side |
| 11 | src/v07_exit_tests.rs | compiler (exit programs, opcode catalog) | cat, wc, grep, csv_agg exit programs; opcode catalog vs spec | none | not converted, batch 8 | 0 literal programs: 70 `format!` templates; the four exit programs come from perf/v0_7_exit and need link. |
| 12 | src/v07_fs_clock_args_tests.rs | compiler (runtime: fs, clock, args, codegen scaling) | capability bits, SysArgc/SysArgv, SysExit clamp, linear codegen | check_x64 (files, sys_exit, argc) | partial, batch 2 | 33 programs: 32 green, 1 non-deterministic (clock, not compared: nondet.txt). Not converted: 46 `format!` programs (capability and argument cases) and the codegen scaling assert (timing) |
| 13 | src/v07_net_epoll_tests.rs | compiler (runtime: sockets, epoll) | IPv4/IPv6 TCP and UDP opcodes, epoll | check_m8 (sockets) | partial, batch 2 | 32 programs, all green. Not converted: 73 `format!` programs (socket and epoll parameter sweeps, run in Rust with the loopback address) |
| 14 | src/v08_chan_tests.rs | compiler (runtime: channels) | bounded MPMC channels, close, Tier 0 == AOT | check_m8 (channels) | partial, batch 2 | 43 programs: 42 green, 1 unsupported (an x64 compile failure with exit 71 and no message on the region-u8 channel). 002 and 005 (asm rejected channel slot and capacity at parse level) and 035, 039, 041 (channel values differed) were red and are green now. Not converted: 37 `format!` programs |
| 15 | src/v08_exit_tests.rs | compiler (runtime, HTTP server) | thread-per-core HTTP KV server, opcode catalog | none | not converted, batch 8 | 0 literal programs: 140 `format!` templates; the HTTP KV server is a long-running service, not a program result. benchmark gate (Go/Axum) is a tools/bench item |
| 16 | src/v08_stdlib_http_tests.rs | compiler (stdlib under runtime) | HTTP/1.1 parser, formatter, shard envelope | check_conv (golden/conv, batch 5) | partial, batch 5 | 5 programs, all green. |
| 17 | src/v08_task_epoll_tests.rs | compiler (runtime: tasks, epoll) | TaskSpawn/Join/Self, SysCpuCount, epoll | check_m8 (tasks) | partial, batch 2 | 38 programs: 24 green, 14 unsupported in the Rul verifier (opcodes 139-144, the channel and task ops). 027, 032 and 037 were red (x64 binary exits 75) and are green now: tasks are coroutines (see Tasks above). Not converted: 98 `format!` programs |
| 18 | src/v09_diagnostics_tests.rs | compiler (check diagnostics) + MCP | structured diagnostics codes and hints; MCP closed loop | check_cli (partial) | partial, batch 3 | 15 programs: 14 green, 1 unsupported (vfy: column operand, 011). Not converted: 59 `format!` programs (the exhaustive code table is built in Rust); the MCP closed loop is tools track |
| 19 | src/v09_exit_tests.rs | compiler (runtime, sqlite service) | sqlite HTTP service, close window, lock contention | none | not converted, batch 8 | 0 literal programs: 118 `format!` templates; the sqlite HTTP service is a long-running process. |
| 20 | src/v09_ffi_aot_tier0_tests.rs | compiler (FFI, AOT, Tier 0) | libc/libm FFI bridge, Tier 0 vs AOT | check_m8 (ffi), check_conv (golden/conv, batch 5) | partial, batch 5 | 6 programs: 6 green. |
| 21 | src/v09_ffi_format_tests.rs | compiler (verifier, RLFF format, FFI opcodes) | CAP_FFI, RLFF v1, FfiBuf/FfiCall bounds | check_vfy (ffi_meta mutants) | partial, batch 2 | 48 programs: 47 green, 1 non-deterministic (clock, nondet.txt). 042 (export chan false positive) was red and is green now. The FFI calls run only as error paths: both sides fail with the same undefined-symbol message (the binary path in stderr is written as BIN). Not converted: 35 `format!` programs and the FFI calls that need the real libraries |
| 22 | src/v09_rul50_tests.rs | bench corpus | RUL-50 corpus and oracle integrity | check_x64 (bench/rul50) | out of scope | bench track (WP-bench) |
| 23 | src/v10_aarch64_tests.rs | compiler (AArch64 backend) | AArch64 ELF64 static and dynamic, NEON columnar | check_conv (golden/conv, batch 4), check_aarch64 (structure) | partial, batch 4 | 22 programs: 17 green, 4 unsupported (x64 opcodes 27, 1b; vfy opcode 143), 1 non-deterministic (004). Execution PENDING-CI. |
| 24 | src/v10_conformance_tests.rs | compiler (conformance, both arches) | 64-program cross-arch conformance, .rl v1.0 freeze | check_x64, check_aarch64 | partial, batch 3 | 4 literal programs: 3 green, 1 unsupported (opcode 0x1D, 003). Not converted: 164 `format!` programs (the 64-program suite is generated in Rust); the AArch64 side is structure only (PENDING-CI) |
| 25 | src/v10_fuzz_tests.rs | compiler (verifier, reader, Tier 0) | adversarial byte fuzzing, differential structured fuzzing | check_vfy, check_reader, check_conv (golden/conv, batch 6) | partial, batch 6 | 1 literal program, green. The byte and structured fuzz campaigns are rewritten in Rul as `rul-bench --fuzz` (`cli/8_fuzz.rul`, its own SplitMix64 generators over the Rul tools; check_bench) |
| 26 | src/v10_mcp_rc2_tests.rs | MCP | rul-mcp server onboarding | check_mcp (not in gate) | out of scope | tools track (WP-mcp) |
| 27 | src/v11_proof_window_record_slab_tests.rs | compiler (verifier, proof window, record, slab) | FuncProofBase, RUL-E093, record schema, slab ABA | check_vfy (partial) | partial, batch 3 | 25 literal programs: 21 green, 4 unsupported (x64 program shape 0x0E: 011, 012, 024; vfy proof rule 1: 021). Not converted: 63 `format!` programs (proof-window and slab sweeps) |
| 28 | src/v11_rlfx_shared_lib_tests.rs | compiler (shared library, RLFX) | RLFX codec, verifier, linker, dlopen traps, AArch64 ET_DYN | check_conv (golden/conv, batch 4), check_m7 (not in gate) | partial, batch 4 | 14 programs: 8 green, 6 unsupported (vfy c_export buffer parameter). 009 (entry arity) and 011 (ET_DYN) were red and are green now: the mode is explicit (see below).. |
| 29 | src/v11_worker_ffi_pthread_tests.rs | compiler (FFI worker, pthread, AArch64 ELF64) | RLFF v2 worker_safe codec, ET_DYN epilogue ABA | check_conv (golden/conv, batch 4), check_m8 (partial) | partial, batch 4 | 13 programs: 11 green, 2 unsupported (x64 opcode 40 at 010 and 012). |
| 30 | src/v12_client_protocols_tls_tests.rs | compiler (stdlib under runtime: json, http client, tls) | RFC 8259 tape, chunked, websocket, TLS loopback | check_conv (golden/conv, batch 6) | partial, batch 6 | 2 programs, both green. |
| 31 | src/v12_macos_macho_kqueue_tests.rs | compiler (macOS backend) + CLI/MCP | arm64 Mach-O, no svc, kqueue ABI | check_macos (not in gate), check_conv (golden/conv, batch 5) | partial, batch 5 | 20 programs: 15 green, 5 unsupported (vfy opcodes 139, 144; vfy c_export buffer parameter; x64 opcode 40 at 002). MCP/CLI-fuzz part out (tools) |
| 32 | src/v12_mcp_paths_lint_tests.rs | MCP and lint | MCP file paths, lint advisors, optimize rewrite | check_mcp (not in gate) | out of scope | tools track: lint needs decompile (WP-opt lint, WP-tools) |
| 33 | src/v12_sqlite_stmt_stdlib_tests.rs | compiler (stdlib under runtime: sqlite_stmt) | sqlite statements, WAL, blob/NULL guards | none | not converted, batch 8 | 0 literal programs: 27 `format!` statements; the three `cap` lines are inside templates. |
| 34 | src/v12_stdlib_codecs_and_caps_tests.rs | compiler (stdlib: hex, base64, sha256; caps) | RFC vectors, large SQL and blobs, http client multi-MiB | check_x64 (partial), check_conv (golden/conv, batch 6) | partial, batch 6 | 2 programs, both green. |
| 35 | src/v12_windows_pe64_wsapoll_tests.rs | compiler (Windows PE64 backend) + CLI/MCP | PE32+ structure, imports, reuseport, host parity | check_windows (not in gate), check_conv (golden/conv, batch 5) | partial, batch 5 | 18 programs: 13 green, 4 unsupported (x64 opcode 40 at 002; vfy opcode 139 at 009, 014, 016). 011 (ET_DYN) was red and is green now: the mode is explicit (see below). 1 non-deterministic (017). MCP/CLI-fuzz part out (tools) |
| 36 | src/v13_multicolumn_zonemap_tests.rs | compiler (engine: zone maps, multi-column) | zone-map pruning soundness, IEEE-754 edges, differential fuzz | none | not converted, batch 8 | 0 literal programs: 11 `format!` generators and differential fuzz (Rust RNG); engine parts are out of the Rul list. Tier 2 / engine.rs (WP-runtime, not in the Rul scope) |
| 37 | src/v13_verified_program_tests.rs | compiler (VerifiedProgram, engine) | fail-closed verification, columnar parity, concurrency | none | partial, batch 3 | 4 literal programs, all green. Not converted: 14 `format!` programs; concurrency, zero-verify-tax and multi-core parts are threading and timing asserts with no program output |
| 38 | tests/cli_aarch64_v10.rs | compiler CLI (build --target) + installer | build target flags and rejection; install.sh extraction | check_conv (golden/conv, batch 6) | partial, batch 6 | 1 literal program, green. install.sh part is distribution, out |
| 39 | tests/cli_autotune_cost_model.rs | autotune | RUL_TEST_COST_MODEL policy choice | check_tools (autotune) | out of scope | tools track |
| 40 | tests/cli_chan_v08.rs | compiler CLI (channels, run --diff-ro, check) | scalar channels, Tier 0 vs AOT | check_m8 (channels), check_conv (golden/conv, batch 6) | partial, batch 6 | 1 literal program, green. |
| 41 | tests/cli_check_v06.rs | compiler CLI (check) | check inline static cost and --json; new scaffold | check_conv (golden/conv, batch 7) | partial, batch 7 | 3 literal programs, all green. `new` is WP-cli, not in gate |
| 42 | tests/cli_compact_rul.rs | decompile CLI + MCP | rul decompile --compact, MCP compact modes | none | out of scope | decompile and MCP (WP-tools) |
| 43 | tests/cli_diagnostics_v09.rs | compiler CLI (check --module/--json, link JSON) | diagnostics JSON for check and link | check_conv (golden/conv, batch 7) | partial, batch 7 | 5 programs: 4 green, 1 non-deterministic (not compared). link part out of list |
| 44 | tests/cli_exit_v07.rs | compiler CLI (run of linked exit programs) | four exit programs, diff-ro | check_vfy (source-only corpus), check_x64 (perf/v0_7_exit) | not converted, batch 7 | The four programs are files under perf/v0_7_exit/, not literals, and they run only after `rul link --cap 0x118` (link is out of the owner's list). Their golden entries are source-only rejects (UnresolvedImport), so they cannot run standalone. link step out of list |
| 45 | tests/cli_exit_v08.rs | compiler CLI (build and run of HTTP KV server) | build and run of the server | none | not converted, batch 8 | 0 literal programs: 16 `format!` templates; the test builds and runs a long-running HTTP server. link step out of list |
| 46 | tests/cli_exit_v09.rs | compiler CLI (check, build, run of sqlite service) | check, build, run | none | not converted, batch 8 | 0 literal programs: 20 `format!` templates; the test builds and runs a long-running sqlite service. link step out of list |
| 47 | tests/cli_fs_v07.rs | compiler CLI (check --json capability_mask, run) | fs capability mask, run modes | check_conv (golden/conv, batch 7) | partial, batch 7 | 4 literal programs, all green. |
| 48 | tests/cli_graph.rs | graph | DOT, Mermaid, JSON exporter | check_tools (graph) | out of scope | tools track |
| 49 | tests/cli_io_regions.rs | compiler CLI (run with I/O regions) | stdin and stdout forwarding through regions | check_conv (golden/conv, batch 7) | partial, batch 7 | 1 literal program, green. |
| 50 | tests/cli_link_v06.rs | link (run and check in scope) | link end to end, capability escalation | check_conv (golden/conv, batch 8) | partial, batch 8 | 5 literal programs, all green. Link end to end is outside the owner's list. link is not in the owner's list; run and check parts in scope |
| 51 | tests/cli_optimize.rs | compiler CLI (optimize, build -O, link -O) | optimize flags, dead verify errors | check_opt (partial), check_conv (golden/conv, batch 8) | partial, batch 8 | 6 literal programs, all green. |
| 52 | tests/cli_report_issue.rs | issue | report-issue preview and submit | check_issue (not in gate) | out of scope | tools track (WP-issue) |
| 53 | tests/cli_shared_lib_v11.rs | compiler CLI (shared library check, build, dlopen) + MCP | shared library check, build and dlopen; toolchain version | check_m7 (not in gate), check_conv (golden/conv, batch 8) | partial, batch 8 | 2 literal programs, green. MCP part out (tools). MCP part out (tools); version is WP-cli |
| 54 | tests/desktop_host_v12.rs | example desktop host app | builds desktop core and plugins, runs a Rust host | none | out of scope | example application harness (examples/desktop_host), not a compiler test; its compile step is covered by the shared-library rows |
| 55 | tests/mcp_stdio_v10.rs | MCP | stdio server end to end, report-issue preview | check_mcp (not in gate) | out of scope | tools track (WP-mcp) |
| 56 | tests/selfhost_rl_reader.rs | compiler front end (.rl reader) | selfhost reader equals Rust reader byte for byte | check_reader (483 images), check_conv (golden/conv, batch 8) | partial, batch 8 | 3 literal programs, green. this is the Rust test of the reader; check_reader is its Rul counterpart |
