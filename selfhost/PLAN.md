# Self-hosting plan: all platforms, then remove Rust

Status: plan, not started beyond Phases 1–3 (Linux x86_64). Nothing here is committed.

## Decisions (confirmed)

- Source file size limit for rul-lang selfhost: 5000 lines per `.rul` file (confirmed by the user). The
  generated checked-in `selfhost/x64.rul` (2900 lines) and `selfhost/vfy.rul` (6200+ lines) are within
  or near this limit; `vfy.rul` must be brought under 5000 lines or split.
- Targets: `X86_64Linux`, `AArch64Linux`, `AArch64Macos`, `X86_64Windows`. These match the Rust
  AOT targets in `src/aot.rs`.
- Shared libraries are in scope: `.so` (ELF ET_DYN), `.dylib` (Mach-O MH_DYLIB), `.dll` (PE
  export table), plus the generated C header. Format: RLFX v1 (`docs/rul_v1_1_v1_2_rfc.md`, section 5d).
- Wasm is out of scope. A later plan will cover it.
- Runtime: written in Rul. Each backend lowers the system opcodes (`SysRead`, `SysWrite`,
  `SysOpenAt`, `SysClockGettime`, ...) to its own OS calls:
  - Linux: direct syscall instruction.
  - macOS: calls through libSystem (no raw `svc`).
  - Windows: calls through the import address table (kernel32, ws2_32).
  No hand-written machine-code blobs per OS. `rt/sys.S` is retired once the Linux backend
  covers its cases.
- CI: pushing a branch to GitHub is approved, to run `ubuntu-24.04-arm`, `macos-latest` and
  `windows-latest` runners. The branch name and commits are reported before each push.

## Layers

1. **Platform-neutral front end** (`asm`, `vfy`, reader). Shared by all targets. Needs: f64
   arenas (`lane=f64x8`), `br_table`, `call_table`, `RegionMove`, `record`, float constants,
   and export metadata (RLFX). Golden outputs for `asm` and `vfy` do not depend on the target.
2. **Code generation per ISA.**
   - x86_64: `selfhost/x64.rul` (exists, Linux only; needs the same opcode coverage).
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
- **M3:** Linux x86_64 coverage of the same opcodes in `x64.rul`. Golden: `selfhost/golden/x64`.
  Programs that need FFI, sockets, channels, tasks or `c_export` stay as blockers until
  scheduled (see M8).
- **M4:** AArch64 Linux: A64 encoder, NEON lowering, ELF `e_machine = 183`. Test on CI
  `ubuntu-24.04-arm`. Golden: behaviour only (stdout, stderr, exit code), not bytes.
- **M5:** AArch64 macOS: Mach-O writer, libSystem binding, ad-hoc code signature, and
  `.dylib`. Test on CI `macos-latest`.
- **M6:** Windows x64: PE32+ writer, import directory, `.reloc`, Win64 ABI (shadow space,
  XMM6–XMM15), `VirtualAlloc`, and `.dll` export. Test on CI `windows-latest`.
- **M7:** Shared libraries on Linux x86_64 and AArch64 (`.so`, RLFX v1, C header). Then macOS
  and Windows as M5 and M6 land.
- **M8:** Remaining runtime features: sockets (epoll, kqueue, WSAPoll), channels, tasks, FFI
  (`ffi`, `FfiCall`, `FfiBuf`). Required before Rust can be removed if the golden set uses
  them. Check the golden set first; the blockers are listed in the last report.
- **M9:** Remove Rust: `src/`, `Cargo.toml`, `Cargo.lock`, `tests/*.rs`. Replace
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

- Arena programs in the golden set are run without a data argument (expected exit 64). The real
  path reads a data file from argv[1]. Fix the golden runs before M2 is judged complete.
- Reduction order for f64 sums must match the Rust AOT bit for bit, or the comparison must
  define a tolerance explicitly.
- `selfhost/x64.rul` is 2606 lines. Split it when M3 starts.
- Mach-O code signature and PE import tables are the largest unknowns. Read `src/aot_macos.rs`
  and `src/aot_windows.rs` before estimating M5 and M6.
