# M6: Windows x64 backend in Rul (PE32+, Win64 ABI, imports, .dll exports)

Status (2026-12-28): implemented in `rux/x64.rux` and `rux/x6/pe.rux`, built with `TARGET_WIN = 1`. Programs with an arena input are not in its gate.
Gate: `rux/check_windows.sh`; on x86_64 Linux it checks the structure of 12 images, and it runs them only on the target system.
A second gate, `rux/check_windows_regions.sh`, covers regions.
The text below is the design from before the work. The Rust files it names were removed on 2026-12-20 (`75f5cd54`).
Source of truth: `src/aot_windows.rs` (2,697 lines), `src/aot_windows_rt.rs` (5,979 lines),
and the shared x86-64 emitter in `src/aot.rs` (Windows paths behind `WinEmitGuard`, `:20845`).
Every `file:line` below was checked by grep or read in the worktree at `f08dc08`.
Milestone text: `doc/PLAN.md` M6 ("PE32+ writer, import directory, `.reloc`, Win64 ABI
(shadow space, XMM6-XMM15), `VirtualAlloc`, and `.dll` export. Test on CI `windows-latest`").

## 1. Entry points and the shared x86 emitter

| Item | Location |
|---|---|
| `AotTarget::X86_64Windows` (`IMAGE_FILE_MACHINE_AMD64 = 0x8664`) | `src/aot.rs:68` |
| Compile dispatch (executable) | `src/aot.rs:439`-`:495` |
| Structured (scalar) Windows path | `src/aot.rs:2620` `compile_structured_to_pe64_bytes` |
| Shared x86-64 machine-code emitter | `src/aot.rs:18775` `emit_x86_64_machine_code` |
| Emit guard that switches on Windows ABI | `src/aot.rs:20845` `WinEmitGuard` (6 uses in `aot.rs`) |
| Helper finalizer (appends stubs, returns IAT and data patch lists) | `src/aot.rs:21002` `win64_finalize_helpers` |
| PE builder | `src/aot_windows.rs:973` `build_pe64_image` |
| PE input struct | `src/aot_windows.rs:918` `Pe64BuildInput`; exports `:912` `Pe64Export` |
| PE validator (test-oriented) | `src/aot_windows.rs:1566` `validate_pe64_image` |
| Runtime helper stubs | `src/aot_windows_rt.rs:55` `WinHelperStubKind` (34 stubs, `:92`) |
| Helper emit function | `src/aot_windows_rt.rs:582` `emit_win_helper_stub` |
| Columnar arena loader (Windows) | `src/aot_windows_rt.rs:5871` `emit_win_columnar_arena_loader` |
| Columnar stdout + exit | `src/aot_windows_rt.rs:5974` `emit_win_columnar_stdout_exit` |

Shared-lib (`.dll`) output for the scalar path: `src/aot.rs:16648`-`:16668` builds
`Pe64Export { name, text_offset }` for each export and passes `exports: Some(...)`.
Not ported yet: the Rul driver refuses `rul build --shared --target x86_64-windows` ("not ported to Rul
yet", exit 2) instead of writing an ELF under a `.dll` name, and the MCP server's `rul_compile_standalone`
refuses a shared `x86_64-windows` build the same way (exit 4).

The Windows executable path does not use `compile_aarch64_*`. Columnar programs go through
`emit_x86_64_machine_code`, with `WinEmitGuard::enter(true)` (`src/aot.rs:451`; also `:2646`
for the structured path). So the Rul x86 emitter (`rux/x64.rul`) must grow a Win64 mode,
not a separate Windows emitter.

## 2. PE32+ file layout

### 2.1 Constants

| Name | Value | Line |
|---|---|---|
| `PE_DOS_MAGIC` | `0x5A4D` (`MZ`) | `src/aot_windows.rs:15` |
| `PE_LFANEW` | `0x80` | `:17` |
| `PE_NT_SIGNATURE` | `0x0000_4550` (`PE\0\0`) | `:19` |
| `IMAGE_FILE_MACHINE_AMD64` | `0x8664` | `:21` |
| `PE32PLUS_MAGIC` | `0x020B` | `:23` |
| `IMAGE_FILE_CHAR_EXE` | `0x0022` | `:26` |
| `IMAGE_FILE_CHAR_DLL` | `0x2022` | `:28` |
| `IMAGE_SCN_*` section flags | `:52`-`:58` (also listed in section 2.6) | |
| `PE_EXE_IMAGE_BASE` | `0x1_4000_0000` | `:33` |
| `PE_DLL_IMAGE_BASE` | `0x1_8000_0000` | `:35` |
| `PE_SECTION_ALIGNMENT` | `0x1000` | `:38` |
| `PE_FILE_ALIGNMENT` | `0x200` | `:40` |
| `PE_SIZE_OF_HEADERS` | `0x400` | `:42` |
| `PE_TEXT_RVA` | `0x1000` | `:44` |
| `IMAGE_SUBSYSTEM_WINDOWS_CUI` | `3` | `:47` |
| `IMAGE_DLLCHAR_ASLR_NX` | `0x0160` (`HIGH_ENTROPY_VA 0x20 \| DYNAMIC_BASE 0x40 \| NX_COMPAT 0x100`) | `:49` |

### 2.2 File order

1. DOS header, 64 bytes, then the 64-byte DOS stub at `0x40..0x80` (`DOS_STUB_64`, `:931`).
2. `PE\0\0` at `0x80` (`:1351`).
3. COFF file header, 20 bytes at `0x84` (`:1352`-`:1364`).
4. Optional header PE32+, 240 bytes (`:1365`-`:1421`), then 16 data directories (128 bytes).
5. Four section headers, 40 bytes each (`:1422`-`:1476`).
6. Headers padded to `PE_SIZE_OF_HEADERS = 0x400` (`:1478`).
7. Raw section data: `.text` at file offset `0x400`, then `.rdata`, `.data`, `.reloc`, each aligned to
   `0x200` (`PE_FILE_ALIGNMENT`).

### 2.3 DOS header (fields written at `:1339`-`:1346`)

| Offset | Field | Value | Line |
|---|---|---|---|
| 0 | `e_magic` | `0x5A4D` | `:1339` (via `PE_DOS_MAGIC`) |
| 2 | `e_cblp` | `0x0090` | `:1340` |
| 4 | `e_cp` | `0x0003` | `:1341` |
| 8 | `e_cparhdr` | `0x0004` | `:1342` |
| 12 | `e_maxalloc` | `0xFFFF` | `:1343` |
| 16 | `e_sp` | `0x00B8` | `:1344` |
| 24 | `e_lfarlc` | `0x0040` | `:1345` |
| 60 | `e_lfanew` | `0x80` | `:1346` |

The DOS stub text is `"This program cannot be run in DOS mode.\r\n$"` (`:930`). The `\r\n` there
is inside the stub, not in program output.

### 2.4 COFF file header (`:1351`-`:1364`)

| Offset from `PE\0\0` | Field | Value |
|---|---|---|
| 4 | `Machine` | `0x8664` (`:1352`) |
| 6 | `NumberOfSections` | 4 (`:1353`) |
| 8 | `TimeDateStamp` | 0, deterministic (`:1354`) |
| 12 | `PointerToSymbolTable` | 0 (`:1355`) |
| 16 | `NumberOfSymbols` | 0 (`:1356`) |
| 20 | `SizeOfOptionalHeader` | 240 (`:1357`) |
| 22 | `Characteristics` | `0x0022` exe, `0x2022` dll (`:1358`-`:1363`) |

### 2.5 Optional header PE32+ (`:1365`-`:1421`)

| Offset (from optional header) | Field | Value | Line |
|---|---|---|---|
| 0 | `Magic` | `0x020B` | `:1378` |
| 2 | `MajorLinkerVersion` / `Minor` | 14 / 0 | `:1379`-`:1380` |
| 4 | `SizeOfCode` | `.text` raw size | `:1381` |
| 8 | `SizeOfInitializedData` | `size_of_init_data` | `:1382` |
| 12 | `SizeOfUninitializedData` | 0 | `:1383` |
| 16 | `AddressOfEntryPoint` | `entry_rva` | `:1384` |
| 20 | `BaseOfCode` | `0x1000` | `:1385` |
| 24 | `ImageBase` (u64) | `0x1_4000_0000` exe, `0x1_8000_0000` dll | `:1386` |
| 32 | `SectionAlignment` | `0x1000` | `:1387` |
| 36 | `FileAlignment` | `0x200` | `:1388` |
| 40 | `MajorOperatingSystemVersion` / `Minor` | 6 / 0 | `:1389`-`:1390` |
| 44 | `MajorImageVersion` / `Minor` | 1 / 0 | `:1391`-`:1392` |
| 48 | `MajorSubsystemVersion` / `Minor` | 6 / 0 | `:1393`-`:1394` |
| 52 | `Win32VersionValue` | 0 | `:1395` |
| 56 | `SizeOfImage` | computed | `:1396` |
| 60 | `SizeOfHeaders` | `0x400` | `:1397` |
| 64 | `CheckSum` | 0 | `:1398` |
| 68 | `Subsystem` | 3 (CUI) | `:1399` |
| 70 | `DllCharacteristics` | `0x0160` | `:1400` |
| 72 | `SizeOfStackReserve` (u64) | `0x20_0000` (2 MiB) | `:1401` |
| 80 | `SizeOfStackCommit` (u64) | `0x1_0000` (64 KiB) | `:1402` |
| 88 | `SizeOfHeapReserve` (u64) | `0x10_0000` (1 MiB) | `:1403` |
| 96 | `SizeOfHeapCommit` (u64) | `0x1000` (4 KiB) | `:1404` |
| 104 | `LoaderFlags` | 0 | `:1405` |
| 108 | `NumberOfRvaAndSizes` | 16 | `:1406` |

Data directories (`:1408`-`:1421`), each `(RVA, Size)`:

| Index | Directory | Value | Line |
|---|---|---|---|
| 0 | Export table | `(export_dir_rva, export_dir_size)`, zero for exe | `:1413` |
| 1 | Import table | `(import_dir_rva, import_dir_size)` | `:1414` |
| 5 | Base relocation | `(reloc_rva, reloc_vsize)` | `:1415` |
| 12 | IAT | `(data_rva, iat_size)` (IAT is at the start of `.data`) | `:1416` |

All other entries are zero.

### 2.6 Sections (`:1441`-`:1476`)

| Name (8 bytes) | Characteristics | Contents | Source |
|---|---|---|---|
| `.text\0\0\0` | `IMAGE_SCN_TEXT` (`0x6000_0020`) | machine code, `RVA 0x1000` | `:1443`, `:1441` |
| `.rdata\0\0` | `IMAGE_SCN_RDATA` (`0x4000_0040`) | `const_data`, import descriptors, ILTs, DLL names, Hint/Name, export directory (DLL) | `:1452`, `:1044`-`:1050` |
| `.data\0\0\0` | `IMAGE_SCN_DATA` (`0xC000_0040`) | IAT, then globals, then the 4 KiB shared-context pool (DLL only) | `:1461`, `:1121`-`:1140` |
| `.reloc\0\0` | `IMAGE_SCN_RELOC` (`0x4200_0040`) | one 12-byte base-relocation block | `:1470`, `:1260`-`:1266` |

Section RVAs are computed in order: `.text` at `0x1000`, then each next section at the previous
RVA plus `align_up(vsize, 0x1000)`. `SizeOfImage` is the end of `.reloc` (`:1270`-`:1275`).

### 2.7 `.rdata` internal layout (comment at `:1043`-`:1050`)

```
[0 .. const_data.len())              program.const_data (8-byte aligned after)
[import_dir_off ..]                  (dll_count + 1) * 20 bytes IMAGE_IMPORT_DESCRIPTOR
[ilt_off ..]                         per DLL: (sym_count + 1) * 8 bytes ILT (8-byte aligned)
[dll_names_off ..]                   NUL-terminated DLL names
[hint_names_off ..]                  2-byte aligned: u16 hint = 0, ASCII symbol, NUL
[export_dir_off ..] (DLL only)       IMAGE_EXPORT_DIRECTORY (40 bytes), EAT, ENPT, EOT, names
```

The IAT is in `.data` (`:1063`-`:1075`), one 8-byte slot per import, per DLL. Each IAT slot holds
the RVA of the Hint/Name entry until the loader overwrites it. Import descriptors are filled
after `data_rva` is known (`:1237`-`:1259`).

### 2.8 Writable globals in `.data` (`:1121`-`:1131`)

After the IAT: `WsaInitState` (u32, +0), `FfiBridgeSessionToken` (u64, +8), `SqliteInitState`
(u32, +16), `FfiBridgeActiveConns` (u32, +24). The 64-slot shared-context pool
(`:325`-`:329`) is reserved only for `.dll` images (`:1132`-`:1140`).

## 3. Export directory (`.dll`)

- Built in `.rdata` by `build_pe64_image` (`:1142`-`:1222`).
- Names are sorted lexicographically (`:1145`, `sorted: Vec<&Pe64Export>`).
- `IMAGE_EXPORT_DIRECTORY` (40 bytes) field order (`:1201`-`:1204`): `Characteristics = 0`,
  `TimeDateStamp = 0`, `MajorVersion = 0`, `MinorVersion = 0`, `Name` (RVA of the DLL name),
  `Base = 1`, `NumberOfFunctions`, `NumberOfNames`, `AddressOfFunctions`, `AddressOfNames`,
  `AddressOfNameOrdinals`.
- Export directory is data directory 0 (`:1413`).

## 4. Import directory

### 4.1 DLLs and symbols

The import builder collects `(dll, symbol)` pairs in order of first use (`:983`-`:1008`).
Imports are added only if referenced. `kernel32.dll!ExitProcess` is always added
(`:1030`), so the import directory is never empty.

`WinImportKind::dll_name` (`src/aot_windows.rs:203`-`:251`) gives the DLL for each import:

| DLL | Symbols (from `WinImportKind`, `:146`-`:310`) |
|---|---|
| `kernel32.dll` | 26 symbols, including `ExitProcess`, `VirtualAlloc`/`VirtualProtect`/`VirtualFree`, `GetStdHandle`, `ReadFile`, `WriteFile`, `CreateFileW`, `GetFileSizeEx`, `MultiByteToWideChar`, `WideCharToMultiByte`, `GetCommandLineW`, `CreateThread`, `WaitForSingleObject`, `QueryPerformanceCounter` (`:203`-`:230`) |
| `shell32.dll` | `CommandLineToArgvW` (`:231`) |
| `api-ms-win-core-synch-l1-2-0.dll` | `WaitOnAddress`, `WakeByAddressAll` (`:232`) |
| `ws2_32.dll` | 17 symbols, including `WSAStartup`, `socket`, `bind`, `connect`, `sendto`, `recvfrom`, `WSAPoll` (`:249`) |
| `sqlite3.dll` | `Sqlite3Initialize` (`:250`), only with FFI that targets sqlite (`:411`, `:421`) |

The PLAN says "kernel32, ws2_32". The Rust code also imports `shell32.dll`,
`api-ms-win-core-synch-l1-2-0.dll`, and (conditionally) `sqlite3.dll`. Rul must import all of them.
User FFI imports are mapped by `map_soname_to_windows_dll` (`:356`): `libc.so.6`, `libm.so.6`,
`msvcrt.dll`, and `libsystem.b.dylib` all become `ucrtbase.dll` (`:359`-`:360`).

### 4.2 Import descriptor and ILT

- `IMAGE_IMPORT_DESCRIPTOR` = 20 bytes, one per DLL plus a null terminator (`:1046`).
- ILT and IAT entries are 8 bytes. Each entry is a RVA of the Hint/Name (or an ordinal flag).
  The IAT starts as a copy of the ILT.
- Hint/Name: `u16 hint = 0`, ASCII name, NUL, 2-byte aligned (`:1090`-`:1110`).

### 4.3 Call sites

Imported functions are called through the IAT with `emit_win64_iat_call` (`src/aot_windows.rs:601`):

```
mov  r11, rsp                ; 49 89 E3
and  rsp, -16                ; 48 83 E4 F0
sub  rsp, 48                 ; 48 83 EC 30  (32 shadow + 8 pad + 8 saved rsp)
mov  [rsp+40], r11           ; 4C 89 5C 24 28
call qword ptr [rip+disp32]  ; FF 15 disp32   (patched via win_iat_patches)
mov  rsp, [rsp+40]           ; 48 8B 64 24 28
```

The source comment at `:602` is self-correcting. The bytes are the reference.
Stack is 16-byte aligned at the `call`. Shadow space is 32 bytes.

Helper stubs (`aot_windows_rt.rs`) use `sink.call_iat_raw` (for example `:594` for
`ExitProcess`), which uses the same pattern.

## 5. Relocations (`.reloc`)

- One block, written at `:1260`-`:1266`: `PageRVA = 0x1000`, `BlockSize = 12`, and two entries
  of type 0 (`IMAGE_REL_BASED_ABSOLUTE`, padding). **No fixups are emitted.**
- `DataDirectory[5]` points at this block (`:1415`).
- The image is still marked `DYNAMIC_BASE` (`:1400`). That works only because the code uses
  RIP-relative addressing and the IAT holds RVA-based import names. The emitter does not
  write absolute 64-bit addresses. Checked by reading the emitter comments in `aot_windows.rs`
  and `aot_windows_rt.rs`. Not checked byte by byte.
- If the Rul port adds any absolute address (for example a function-pointer table in `.data`),
  it must add real `IMAGE_REL_BASED_DIR64` entries (type 10) and set `BlockSize` accordingly.
  Decide this before M6 starts.

## 6. Win64 ABI

### 6.1 Calls, stack and non-volatile registers

- Caller reserves 32 bytes of shadow space; 16-byte alignment at `call`
  (`src/aot_windows.rs:598`). Args 1-4 in `RCX`, `RDX`, `R8`, `R9`; args 5 and 6 at
  `[rsp+32]` and `[rsp+40]` at the call site. The stub comment at `src/aot_windows.rs:2613`
  labels the same slots `arg4` and `arg5` (0-based naming).
- Helper frames include shadow space, e.g. `emit_stub_prologue(code, 64)` (`aot_windows_rt.rs:679`).
- Callee-saved: `RBX`, `RBP`, `RDI`, `RSI`, `R12`-`R15`, and `XMM6`-`XMM15`.
  `emit_win64_save_xmm6_15(code, base)` (`src/aot_windows.rs:623`) writes 10 `MOVDQU` stores
  (`F3 0F 7F`, and `F3 44 0F 7F` for XMM8-15), 160 bytes. The mirror is `:637`.
  Call sites: `src/aot.rs:8743` and `:8866` (entry and exit, base 0), `:22592` and `:22671`
  (FFI bridge, base 200).
- Scalar allocator mask `SC_ALLOC_XMM_MASK = 0xFFFC` (`src/aot.rs:1918`) allows XMM2-XMM15.
  Any XMM6-15 use must be saved (section 12, item 3).

### 6.3 Hidden `sret`

`sret` does not appear in the Rust backend source (`src/aot.rs`, `src/aot_windows*.rs`).
It appears only in test comments:
`src/v12_windows_pe64_wsapoll_tests.rs:11`, `:102` (a 6-parameter C export with
`RCX = sret`), `:800`. The test describes a Win64 export whose return buffer is passed in
`RCX`. **Unknown:** whether this is emitted by the backend for `CallerBuf` returns, or whether
the test describes a shape the backend never produces. Read the test body before M6 starts.

### 6.4 TEB and stack bounds

`emit_win64_save_teb_stack_bounds` (`src/aot.rs:20910`) reads the stack limits from the TEB for
the stack-overflow check (trap 75). Read offsets not checked in this pass.

## 7. Sys opcodes to imports

Each `Sys*` opcode is a helper stub (`WinHelperStubKind`, `src/aot_windows_rt.rs:55`-`:91`) that
calls one or more imports. Stubs are emitted only when referenced (`:582`, `:1` header comment).

| Opcode group | Stub (emitter, `aot_windows_rt.rs`) | Imports used | Line |
|---|---|---|---|
| `SysExit` | `ExitProcess` helper | `ExitProcess` | `:589`-`:596` |
| stdout / stderr write | `emit_stub_stdout_write_all` (`:675`), `emit_stub_sys_write` (`:1831`) | `GetStdHandle(-11/-12)`, `WriteFile` | |
| stdin read | `emit_stub_sys_read` | `ReadFile` | `:1467` |
| openat / stat | `emit_stub_sys_openat` (`:1077`), `emit_stub_sys_stat_path` (`:2438`), `..._stat_fd` (`:2545`) | `CreateFileW`, `GetFileAttributesExW`, `GetFileInformationByHandle`, `GetFinalPathNameByHandleW` | |
| UTF-8 to UTF-16 path | `emit_stub_utf8_to_utf16_path` | `MultiByteToWideChar` | `:735` |
| close | `emit_stub_sys_close` | `CloseHandle` | `:2116` |
| clock / cpu count | `emit_stub_sys_clock_gettime` (`:2611`), `emit_stub_sys_cpu_count` (`:2687`) | `GetSystemTimePreciseAsFileTime`, `QueryPerformanceCounter`, `GetActiveProcessorCount` | |
| sockets | `emit_stub_sys_socket` (`:2700`) through `emit_stub_sys_recvfrom` (`:4401`) | `ws2_32` set | |
| epoll / eventfd | `emit_stub_sys_epoll_*` (`:4562`-`:5620`), `emit_stub_sys_eventfd` (`:5623`) | `WSAPoll`, `ws2_32` | |
| channel wait | `emit_stub_chan_wait_on_address` (`:5847`), `emit_stub_chan_wakeup_eventfd` (`:5768`) | `WaitOnAddress`, `WakeByAddressAll` | |
| memory, threads | not one stub: `VirtualAlloc`/`VirtualProtect`/`VirtualFree`, `CreateThread` | `kernel32.dll` | in `aot.rs` and `aot_windows_rt.rs` |

Memory: `MEM_COMMIT|MEM_RESERVE` = `0x3000` (`:68`), `PAGE_READWRITE` = `0x04` (`:71`),
`PAGE_NOACCESS` = `0x01` (`:70`), `MEM_RELEASE` = `0x8000` (`:69`). Read-only tables live in
`.rdata`, not `.text`.

Winsock: `WSAStartup(0x0202, &wsadata)` runs once, guarded by `WsaInitState` (`aot_windows.rs:676`).
Socket/FD model: 1,024-slot virtual FD table at `WIN_VFD_TABLE_OFF = 16384`, 32 bytes per slot
(`aot_windows_rt.rs:118`-`:120`).

## 8. Runtime build

- Helper stubs are emitted at the tail of `.text` only when referenced, each called with a
  5-byte `call rel32` (`src/aot_windows_rt.rs:1`-`:6`). `WIN_HELPER_STUB_COUNT = 34` (`:92`).
- The FFI bridge worker is a separate PE (`compile_windows_x86_64_ffi_bridge_worker_pe64`,
  `src/aot_windows.rs:2000`). It is M8 scope.
- Columnar arena loader: opens `argv[1]` with `CreateFileW`, checks size with
  `GetFileSizeEx`, exits with **64** if argv is missing and **66** if the file is short
  (`src/aot_windows_rt.rs:5868`-`:5870`), then maps with `VirtualAlloc`.
- Process argv: `GetCommandLineW` then `CommandLineToArgvW` (shell32), converted to UTF-8 with
  `WideCharToMultiByte(CP_UTF8 = 65001)` into a Linux-style `[argc, argv..., NULL]` (`:742`-`:850`,
  `WIN_CP_UTF8` at `:77`).

## 9. Behaviour the golden tests must allow for

These come from the Rust sources. Compare them with the Linux golden outputs before writing
expected values.

1. **Exit codes.** `SysExit` clamps the code to `0..=63` in the shared emitter
   (`src/aot.rs:12534`, `emit_sc_sys_exit_clamped`). The helper then calls `ExitProcess(edi)`
   (`aot_windows_rt.rs:589`-`:594`). Trap exit codes 70..76 are passed the same way.
   Arena errors are 64 (missing argv) and 66 (short file). Exit codes match Linux.
2. **Line endings.** Stdout and stderr write raw bytes with `WriteFile` (`:675`-`:735`).
   There is no LF-to-CRLF translation anywhere in `src/aot_windows*.rs` (no `\r\n` emitted,
   checked by grep). Golden expected output must use LF.
3. **Console I/O.** No call to `SetConsoleOutputCP` or `SetConsoleCP` exists in the Rust
   backend (grep: no hits). Non-ASCII output written to a real console uses the console's
   default code page. Capture output through a pipe or file in golden runs. Do not compare console
   text with non-ASCII bytes.
4. **Chunking.** `WriteFile` is called with at most `0x7FFF_0000` bytes per call
   (`aot_windows_rt.rs:696`). Partial writes are looped (`:679`-`:735`).
5. **Arguments.** Windows argument parsing (`CommandLineToArgvW`) differs from POSIX shell
   quoting. Golden tests with spaces, quotes or backslashes in arguments may not match Linux.
6. **Paths.** UTF-8 paths go to UTF-16 in an 8,192-byte scratch buffer (`aot_windows_rt.rs:739`).
   Longer paths: behaviour **unknown**.
7. **Errno.** Win32 errors are translated to portable errno by `win32_err_to_portable_errno`
   (`src/aot_windows.rs:436`) and `windows_io_err_to_neg_errno` (`:502`). Numeric values differ
   from Linux. Golden tests that print errno must use the portable values.
8. **Clock and sockets.** Clock output is not deterministic and must not be golden-compared.
   `WSAPoll` readiness semantics differ from `epoll` (out of scope for M6).

## 10. Rust functions to mirror (M6)

- `src/aot_windows.rs`: `build_pe64_image` (`:973`), `patch_rva_rel32` (`:952`),
  `map_soname_to_windows_dll` (`:356`), `emit_win64_iat_call` (`:601`),
  `emit_win64_save_xmm6_15` (`:623`), `emit_win64_restore_xmm6_15` (`:637`),
  `emit_win_init_argv_stub` (`:749`), `win32_err_to_portable_errno` (`:436`).
- `src/aot.rs`: `WinEmitGuard` (`:20845`), `win64_finalize_helpers` (`:21002`),
  `emit_win64_save_teb_stack_bounds` (`:20910`), `compile_structured_to_pe64_bytes` (`:2620`).
- `src/aot_windows_rt.rs`: `emit_win_helper_stub` (`:582`) and the stub bodies in section 7.
  Split the port into at least 4 files (the file is 5,979 lines).
- Optional test readers: `validate_pe64_image` (`:1566`), `list_pe64_imports` (`:1878`),
  `list_pe64_exports` (`:1937`).

## 11. Size estimate (Rul lines)

Method: Rust line count per section times an assumed ratio of **0.25 to 0.35** Rul lines per
Rust line. The ratio is an assumption and has not been measured (see the aarch64 document,
section 8).

| Section | Rust lines | Rul estimate |
|---|---|---|
| PE builder and headers (`aot_windows.rs:973`-`:1497`) | 525 | 130-185 |
| Import and export tables (within the builder) | included above | included above |
| Win64 helpers (`aot_windows.rs:435`-`:972`, excluding tables) | ~380 | 95-135 |
| Argv and init stubs (`aot_windows.rs:749`-`:972`) | ~220 | 55-80 |
| Runtime stubs (`aot_windows_rt.rs:1`-`:5979`) | 5,979 | 1,500-2,100 |
| Win paths in `src/aot.rs` (`WinEmitGuard`, save/restore, structured) | est. 150 | 40-55 |
| **Total M6 (without validator)** | ~7,250 | **~1,800-2,550** |

Validator (`aot_windows.rs:1566`-`:1876`, ~310 lines) adds about 80-110 Rul lines if ported.
Split the runtime into at least 4 Rul files (memory and files, clock and CPU, sockets, channels
and eventfd), each under 1,500 lines.

## 12. Unknowns that block implementation

1. Whether any `CallerBuf` export uses a hidden `sret` pointer in `RCX` (section 6.3). Read
   `src/v12_windows_pe64_wsapoll_tests.rs` around `:100`-`:120` and `:800` first.
2. Whether any absolute 64-bit address is written into `.data` or `.rdata`. If so, `.reloc`
   needs real entries (section 5). Not checked byte by byte.
3. The exact register-save order at the Rul-visible entry (`src/aot.rs:8735`-`:8761`).
4. Whether `WinEmitGuard` changes any encoding in the shared emitter beyond ABI details.
   Six uses in `aot.rs`, not all read.
5. The TEB stack-bounds offsets (`src/aot.rs:20910`). Needed for trap 75.
6. `CreateFileW` behaviour for paths longer than the scratch buffer (section 9.6).
7. Whether `windows-latest` loads the image with `CheckSum = 0` and whether
   `api-ms-win-core-synch-l1-2-0.dll` is present (expected yes; not tested).
8. Whether the sqlite and `ucrtbase` imports (section 4.1) are used by the M6 golden set.
9. The ratio of Rul lines to Rust lines (section 11 assumption).

## 13. Recommendation for the first M6 step

Start with a red test that writes the minimal executable (`.text` with `xor ecx, ecx; call
[ExitProcess]`, one kernel32 import) through the Rul PE writer and checks: the `MZ` magic at 0,
`PE\0\0` at `0x80`, `Machine = 0x8664` at `0x84`, `Magic = 0x020B` at the optional header, and
the import directory RVA in data directory 1. Do this before any runtime stub is ported. The
test runs on Linux with the Rust validator as the oracle, so no Windows runner is needed for it.
Run the first real execution on `windows-latest`.
