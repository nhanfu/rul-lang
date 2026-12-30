# M5: AArch64 macOS backend in Rul (Mach-O 64, libSystem, ad-hoc signature)

Status (2026-12-28): implemented in `rux/aarch64.rux`, built with `TARGET_DARWIN = 1`. Programs with an arena input are not in its gate.
Gate: `rux/check_macos.sh`; on x86_64 Linux it checks the structure of 12 images, and it runs them only on the target system.
The text below is the design from before the work. The Rust files it names were removed on 2026-12-20 (`75f5cd54`).
Source of truth: `src/aot_macos.rs` (2,169 lines), plus the Darwin branches in
`src/aot_aarch64.rs` (`is_macos`, 116 occurrences; `darwin_*` helpers at `:1878`-`:2170`).
Every `file:line` below was checked by grep or read in the worktree at `f08dc08`.
Milestone text: `doc/PLAN.md` M5 ("Mach-O writer, libSystem binding, ad-hoc code
signature, and `.dylib`. Test on CI `macos-latest`").

## 1. Scope and entry points

| Item | Location |
|---|---|
| `AotTarget::AArch64Macos` (`CPU_TYPE_ARM64`, `LC_CODE_SIGNATURE`, `libSystem`) | `src/aot.rs:64` |
| Dispatch for executables and shared libs (shared with Linux arm64) | `src/aot.rs:498`, `src/aot.rs:740` |
| Format predicate | `src/aot.rs:172` `is_macho()` |
| Machine-code emitter (shared with Linux, `is_macos` flag) | `src/aot_aarch64.rs:2725` `compile_aarch64_columnar`, `:17596` `compile_aarch64_structured` |
| Mach-O image builder | `src/aot_macos.rs:1035` `build_macho64_image` |
| Builder input struct | `src/aot_macos.rs:933` `Macho64BuildInput` |
| Ad-hoc signature | `src/aot_macos.rs:853` `build_adhoc_code_signature` (size: `:840` `compute_codesig_blob_size`) |
| SHA-256 (pure Rust) | `src/aot_macos.rs:472` `SHA256_K`, `:539` `SHA256_H0`, `:550` `sha256_compress`, `:604` `sha256_digest` |
| ULEB128 | `src/aot_macos.rs:642` `push_uleb128`, `:656` `read_uleb128` |
| Bind opcodes | `src/aot_macos.rs:678` `build_bind_info` |
| Export trie | `src/aot_macos.rs:710` `ExportTrieNode`, `:715` `insert_export_symbol`, `:787` `build_export_trie` |
| Validator (test-oriented) | `src/aot_macos.rs:1785` `validate_macho64_image`, `:1727` `walk_export_trie` |

The SHA-256 implementation is in-tree and uses no crate. `Cargo.toml` has no `sha2` or
`sha256` dependency (grep). The signature therefore uses the same hash code that M5 must port.

## 2. Constants (exact values from the Rust source)

| Name | Value | Line |
|---|---|---|
| `MACOS_VM_PAGE_SIZE` | `0x4000` (16 KiB) | `:12` |
| `MH_MAGIC_64` | `0xFEED_FACF` | `:14` |
| `CPU_TYPE_ARM64` | `0x0100_000C` | `:16` |
| `CPU_SUBTYPE_ARM64_ALL` | `0` | `:18` |
| `MH_EXECUTE` / `MH_DYLIB` | `2` / `6` | `:20`, `:22` |
| `MH_FLAGS_EXECUTE` | `0x0020_0085` (`MH_NOUNDEFS\|MH_DYLDLINK\|MH_TWOLEVEL\|MH_PIE`) | `:25` |
| `MH_FLAGS_DYLIB` | `0x0010_0085` | `:27` |
| `MACOS_EXEC_BASE_VMADDR` | `0x1_0000_0000` (4 GiB `__PAGEZERO`) | `:30` |
| `LC_SEGMENT_64` | `0x19` | `:38` |
| `LC_SYMTAB` / `LC_DYSYMTAB` | `0x02` / `0x0B` | `:33`, `:34` |
| `LC_LOAD_DYLIB` / `LC_ID_DYLIB` | `0x0C` / `0x0D` | `:35`, `:36` |
| `LC_LOAD_DYLINKER` | `0x0E` | `:37` |
| `LC_UUID` | `0x1B` | `:39` |
| `LC_RPATH` | `0x8000_001C` | `:40` |
| `LC_CODE_SIGNATURE` | `0x1D` | `:41` |
| `LC_DYLD_INFO_ONLY` | `0x8000_0022` | `:42` |
| `LC_MAIN` | `0x8000_0028` | `:43` |
| `LC_BUILD_VERSION` | `0x32` | `:44` |
| `S_ATTR_TEXT_FLAGS` (`__text` section flags) | `0x8000_0400` (pure + some instructions) | `:47` |
| `CSMAGIC_EMBEDDED_SIGNATURE` | `0xFADE_0CC0` | `:60` |
| `CSMAGIC_CODEDIRECTORY` | `0xFADE_0C02` | `:61` |
| `CSSLOT_CODEDIRECTORY` | `0` | `:62` |
| `CS_CODEDIRECTORY_VERSION` | `0x0002_0400` | `:63` |
| `CS_FLAGS_ADHOC_LINKER_SIGNED` | `0x0002_0002` | `:65` |
| `CS_HASHTYPE_SHA256` | `2` | `:66` |
| `CS_PAGE_SIZE_SHIFT` / `CS_PAGE_SIZE` | `12` / `4096` | `:67`, `:68` |
| `DARWIN_LIBSYSTEM_PATH` | `"/usr/lib/libSystem.B.dylib"` | `:71` |
| `DARWIN_DYLD_PATH` | `"/usr/lib/dyld"` | `:73` |
| `DARWIN_DEFAULT_DYLIB_ID` | `"@rpath/librul_out.dylib"` | `:75` |
| `DARWIN_RPATHS` | `@loader_path`, `/opt/homebrew/opt/openssl@3/lib`, `/opt/homebrew/lib`, `/usr/local/lib` | `:77`-`:82` |
| `DARWIN_AT_FDCWD_U64` | `-2` as u64 | `:88` |
| `DARWIN_MAP_PRIVATE_ANON` | `0x1002` | `:99` |

Mach-O 64 constants: `Bind` opcodes at `:50`-`:57` (`BIND_OPCODE_DONE = 0x00`,
`SET_DYLIB_ORDINAL_IMM = 0x10`, `SET_DYLIB_ORDINAL_ULEB = 0x20`,
`SET_SYMBOL_TRAILING_FLAGS_IMM = 0x40`, `SET_TYPE_IMM = 0x50`, `BIND_TYPE_POINTER = 1`,
`SET_SEGMENT_AND_OFFSET_ULEB = 0x70`, `DO_BIND = 0x90`).

Darwin flag values (`O_*`, `F_*`, socket options, `kevent64` filters, `stat` offsets) are at
`:88`-`:131` and `:117`-`:125`. Port them as given. Example: `DARWIN_STAT_ST_SIZE_OFF = 96`
(`:125`), `DARWIN_KEVENT64_SIZE = 48` (`:131`).

## 3. Mach-O file layout as emitted

The builder computes the layout in this order (`build_macho64_image`, `:1035`):

1. Load-command sizes first (`:1086`-`:1135`), so `text_fileoff` is exact.
2. `headers_end = 32 + sizeofcmds` (`:1135`). `text_fileoff = align_up_16(headers_end)` (`:1136`).
   This is **16-byte** alignment, not 16 KiB.
3. `__text`, then optional `__const` (`:1139`-`:1140`), each 16-byte aligned.
4. `__TEXT` segment size = `align_up_16384(text_payload_end)` (`:1148`-`:1151`).
   So `__TEXT` is padded to 16 KiB.
5. `__DATA` starts at `data_fileoff = text_seg_size` (`:1166`). Its size is
   `align_up_16384(data_min_bytes)` (`:1162`-`:1165`).
6. `__LINKEDIT` starts at `data_fileoff + data_seg_size` (`:1170`).
7. Inside `__LINKEDIT`, in this order: bind info (`bind_off = linkedit_fileoff`, `:1232`),
   export trie (`:1233`), symbol table, string table. Then the code signature at
   `codesig_off = align_up_16(raw_str_end)` (`:1238`).
8. `total_file_size = codesig_off + codesig_size` (`:1247`).

### 3.1 Mach-O header (32 bytes, `:1255`-`:1267`)

| Offset | Field | Value | Line |
|---|---|---|---|
| 0 | `magic` | `MH_MAGIC_64` `0xFEED_FACF` | `:1253` |
| 4 | `cputype` | `CPU_TYPE_ARM64` `0x0100_000C` | `:1254` |
| 8 | `cpusubtype` | `CPU_SUBTYPE_ARM64_ALL` (0) | `:1255` |
| 12 | `filetype` | `MH_EXECUTE` (2) or `MH_DYLIB` (6) | `:1256` |
| 16 | `ncmds` | computed at `:1090`-`:1133` | `:1257` |
| 20 | `sizeofcmds` | computed at `:1091` | `:1258` |
| 24 | `flags` | `MH_FLAGS_EXECUTE` or `MH_FLAGS_DYLIB` | `:1259`-`:1265` |
| 28 | `reserved` | 0 | `:1266` |

### 3.2 Load commands, in emitted order

Source order is the `write` order at `:1269`-`:1600`. The size accounting matches it.

| # | Command | Condition | Size | Notes |
|---|---|---|---|---|
| 1 | `LC_SEGMENT_64 __PAGEZERO` | exe only (`:1094`) | 72 | vmaddr 0, fileoff 0, size `0x1_0000_0000` (`:1269`-`:1281`) |
| 2 | `LC_SEGMENT_64 __TEXT` | always | 72 + 80 per section | vmaddr `base_vmaddr`, fileoff 0 (`:1284`-`:1295`). Sections `__text`, optional `__const` (`:1296`-`:1321`). |
| 3 | `LC_SEGMENT_64 __DATA` | always | 72 + 80 | section `__got`, `S_REGULAR` (`:1325`-`:1349`). Dylib: plus shared pool (`:1152`-`:1160`). |
| 4 | `LC_SEGMENT_64 __LINKEDIT` | always | 72 | vmaddr after `__DATA`, fileoff `linkedit_fileoff` (`:1351`-`:1362`) |
| 5 | `LC_ID_DYLIB` | dylib only (`:1101`) | `align8(24 + len + 1)` | `write_lc_dylib` (`:972`) with install name |
| 6 | `LC_DYLD_INFO_ONLY` | always | 48 | bind info and export trie offsets (`:1376`) |
| 7 | `LC_SYMTAB` | always | 24 | (`:1390`) |
| 8 | `LC_DYSYMTAB` | always | 80 | (`:1399`-`:1409`) |
| 9 | `LC_LOAD_DYLINKER` | exe only (`:1111`) | `align8(12 + 14 + 1)` | path `/usr/lib/dyld` (`:1414`) |
| 10 | `LC_UUID` | always | 24 | `derive_deterministic_uuid` (`:1008`), not random |
| 11 | `LC_BUILD_VERSION` | always | 24 | platform 1 (macOS), minos `0x000B_0000` (11.0.0), sdk `0x000E_0000` (14.0.0), ntools 0 (`:1423`-`:1429`) |
| 12 | `LC_MAIN` | exe only (`:1119`) | 24 | `entryoff = text_fileoff`, `stacksize = 0` (`:1431`-`:1436`) |
| 13 | `LC_LOAD_DYLIB` per dylib | always | `align8(24 + len + 1)` | list starts with libSystem (`:1044`), ordinal = index + 1 |
| 14 | `LC_RPATH` per entry | only if an `@rpath/` dylib is used (`:1083`) | `align8(12 + len + 1)` | `DARWIN_RPATHS` (`:1127`-`:1131`) |
| 15 | `LC_CODE_SIGNATURE` | always | 16 | `dataoff = codesig_off`, `datasize = codesig_size` (`:1452`-`:1456`) |

`LC_LOAD_DYLIB` fields (`write_lc_dylib`, `:972`-`:993`): `cmd`, `cmdsize`,
`name.offset = 24`, `timestamp = 2`, `current_version = 0x0001_0000`, `compat_version`.
`compat_version = 0x0001_0000` for index 0 (libSystem) and `0` otherwise (`:1440`-`:1442`).

Dylib list: `dylibs[0] = "/usr/lib/libSystem.B.dylib"` always (`:1044`), and the code checks
`loaded_dylibs.first() == DARWIN_LIBSYSTEM_PATH` in the validator (`:2005`). Other
`RLFF` imports are appended (`:1046`-`:1050`).

### 3.3 Segments and sections

- `__TEXT` (`:1284`-`:1295`): `fileoff 0`, `filesize = vmsize = text_seg_size`,
  `maxprot = initprot = 5` (R+X, `:1293`-`:1294`), one or two sections.
- `__text` (`:1297`-`:1307`): `addr = text_vaddr`, `size = text_size`, `offset = text_fileoff`,
  `flags = S_ATTR_TEXT_FLAGS`.
- `__const` (`:1311`-`:1319`): read-only tables (`errno` table at `:204`, `CallTable`/`BrTable`
  displacements). Present only if `rodata` is non-empty (`:1085`).
- `__DATA` (`:1325`): `maxprot = initprot = 3` (R+W, `:1333`-`:1334`), `filesize = data_seg_size`.
- `__got` (`:1337`-`:1349`): `S_REGULAR`, 8-byte pointer slots, one per `DarwinSym` (or user
  FFI import). Bound by dyld through `LC_DYLD_INFO_ONLY`. Always non-empty: if there are no
  GOT entries, `DarwinSym::Exit` is added (`:1078`-`:1081`).
- `__LINKEDIT`: no sections. Contains `bind`, `export`, `symtab`, `strtab`, `codesig`.

### 3.4 No stubs section

The assembler never emits `__stubs` or `__la_symbol_ptr`. `grep` finds none (count 0). Every
libSystem call is an indirect call through a GOT slot (section 5). Lazy binding is not used.

### 3.5 Symbols

- `LC_SYMTAB` and `LC_DYSYMTAB` (`:1390`-`:1409`): `nextdefsym` counts exports, `nundefsym`
  counts imports. `ilocalsym = nlocalsym = 0` in the emitted layout.
- Exports: `_main` at `text_fileoff` for exe (`:1179`), plus each `(name, code_off)` from
  `Macho64BuildInput.exports` (`:1180`-`:1182`). Names already carry the leading `_`.
- The trie is built by `build_export_trie` (`:787`).

### 3.6 Dylib differences

- `filetype = MH_DYLIB`, `flags = 0x0010_0085`.
- `LC_ID_DYLIB` with `input.dylib_id` or `DARWIN_DEFAULT_DYLIB_ID` (`:1037`).
- No `LC_MAIN`, no `LC_LOAD_DYLINKER`, no `__PAGEZERO`.
- `base_vmaddr = 0` (`:1038`). `__TEXT` starts at file offset 0.
- A shared-pool region in `__DATA` (`:1152`-`:1160`), `adrp` relocs to it (`shared_pool_relocs`,
  `:952`).
- `CS_EXECSEG_MAIN_BINARY` is cleared (`:911`).
- Code-signature identifier is `"librul_out.dylib"` (`:1242`), and `"rul_out"` for exe
  (`:1244`). These are fixed strings, not derived from the output name.

## 4. Ad-hoc code signature (`LC_CODE_SIGNATURE`)

### 4.1 Blob size

`compute_codesig_blob_size` (`:840`-`:847`):
`size = 20 + 88 + len(ident_with_nul) + n_code_slots * 32`, where
`n_code_slots = ceil(codesig_off / 4096)`. Hashes cover `macho[0..codesig_off]`, where `codesig_off` is set at `:1238`.
The code signature is appended after the `__LINKEDIT` data.

### 4.2 CS_SuperBlob (big-endian, `:866`-`:872`)

| Offset | Size | Field | Value |
|---|---|---|---|
| 0 | 4 | `magic` | `0xFADE0CC0` (`CSMAGIC_EMBEDDED_SIGNATURE`) |
| 4 | 4 | `length` | `super_len = 20 + cd_len` |
| 8 | 4 | `count` | 1 |
| 12 | 4 | `BlobIndex.type` | 0 (`CSSLOT_CODEDIRECTORY`) |
| 16 | 4 | `BlobIndex.offset` | 20 |

### 4.3 CS_CodeDirectory, version 0x00020400 (`:874`-`:913`)

Fixed header is 88 bytes. Offsets are from the start of the CodeDirectory (blob offset 20):

| Off | Size | Field | Value / source |
|---|---|---|---|
| 0 | 4 | `magic` | `0xFADE0C02` |
| 4 | 4 | `length` | `cd_len = hash_offset + 32 * n_code_slots` |
| 8 | 4 | `version` | `0x0002_0400` |
| 12 | 4 | `flags` | `0x0002_0002` (`CS_ADHOC \| CS_LINKER_SIGNED`) |
| 16 | 4 | `hashOffset` | `88 + len(ident)` |
| 20 | 4 | `identOffset` | 88 |
| 24 | 4 | `nSpecialSlots` | 0 |
| 28 | 4 | `nCodeSlots` | `ceil(len(prefix) / 4096)` |
| 32 | 4 | `codeLimit` | `len(prefix)` (= `codesig_off`) |
| 36 | 1 | `hashSize` | 32 |
| 37 | 1 | `hashType` | 2 (SHA-256) |
| 38 | 1 | `platform` | 0 |
| 39 | 1 | `pageSize` | 12 (4096 bytes) |
| 40 | 4 | `spare2` | 0 |
| 44 | 4 | `scatterOffset` | 0 |
| 48 | 4 | `teamOffset` | 0 |
| 52 | 4 | `spare3` | 0 |
| 56 | 8 | `codeLimit64` | 0 (use 32-bit `codeLimit`) |
| 64 | 8 | `execSegBase` | 0 |
| 72 | 8 | `execSegLimit` | `text_seg_size` |
| 80 | 8 | `execSegFlags` | 1 (`CS_EXECSEG_MAIN_BINARY`) for exe, 0 for dylib |

Then the identifier (`"rul_out\0"` or `"librul_out.dylib\0"`) at offset 88, then
`n_code_slots` SHA-256 digests of 4096-byte pages (the last page may be short; loop in `build_adhoc_code_signature`).

All fields are big-endian. This is the only big-endian data in the format.

### 4.4 Digest function

`sha256_digest(data)` (`:604`) processes full 64-byte blocks with `sha256_compress` (`:550`),
then pads. Constants `SHA256_K` (64 words, `:472`) and `SHA256_H0` (8 words, `:539`) are the
standard FIPS 180-4 values. The Rul port must include them verbatim. Port the round logic
from `:550`-`:603`. Verify with a known-answer test before the signature is used.

### 4.5 Order of operations

1. Build `__text`, `__const`, `__got`, `__LINKEDIT` payloads with the code signature
   **absent**. `codesig_off` is fixed at this point (`:1238`).
2. Step 6 checks `macho.len() == codesig_off` (`:1564`).
3. Step 7 (`:1569`-`:1578`) computes the signature over `macho[0..codesig_off]`, checks
   `codesig_blob.len() == codesig_size`, and appends the blob (`:1578`).

The `LC_CODE_SIGNATURE` load command already holds `codesig_off` and `codesig_size`, so
these values must be known before step 1 completes. The layout is computed in one pass.

## 5. Calls to libSystem

### 5.1 Import mechanism

- Each libSystem function used by the program is a `DarwinSym` variant (`:344`).
- `darwin_call(sym)` (`src/aot_aarch64.rs:1878`) emits:
  ```
  ADRP  X16, <GOT slot page>     ; patched later via darwin_got_patches
  LDR   X16, [X16, #off]         ; ldr_x_uoff(X16, X16, 0)
  BLR   X16
  ```
  That is 3 instructions (12 bytes). The ADRP+ADD pair is `adrp_add_placeholder` (`:472`).
- The GOT slot is one 8-byte entry in `__DATA,__got`. Dyld fills it from the bind info.
- `build_bind_info` (`:678`) emits `SET_DYLIB_ORDINAL_IMM 1` (libSystem), then for each
  slot: `SET_SYMBOL_TRAILING_FLAGS_IMM` with the symbol name, `SET_TYPE_IMM POINTER`,
  `SET_SEGMENT_AND_OFFSET_ULEB`, `DO_BIND`.
- The `darwin_call` count in `aot_aarch64.rs` is 80. `svc0()` is called 59 times in the file.
  The Darwin path never uses raw `svc` for the operations listed in section 5.3. The
  Linux-only paths keep `svc0`.

Note: `sys_exit_group` (`src/aot_aarch64.rs:2033`) takes the `is_macos` branch and uses a
shared stub (`darwin_exit_calls`), not `svc`. Other Sys opcodes follow the same rule.

### 5.2 Errno

- `___error()` is called through a shared stub (`darwin_call_errno_neg`, `:1888`).
  It reads `*___error()`, maps the Darwin errno to a portable negative errno, and returns it
  in `X0` (table `DARWIN_ERRNO_TABLE`, `:206`, 128 entries; function `darwin_errno_to_portable`,
  `:153`).
- `darwin_call_translate_errno_w0` (`:1896`) maps a positive errno in `W0` to `-portable`.

### 5.3 Sys opcode to libSystem symbol

Symbol strings from `DarwinSym::macho_name` (`:391`-`:443`):

| DarwinSym | Symbol | DarwinSym | Symbol |
|---|---|---|---|
| `Exit` | `__exit` | `Socket` | `_socket` |
| `Error` | `___error` | `Setsockopt` / `Getsockopt` | `_setsockopt` / `_getsockopt` |
| `Mmap` / `Munmap` / `Mprotect` | `_mmap` / `_munmap` / `_mprotect` | `Bind` / `Listen` / `Accept` / `Connect` | `_bind` / `_listen` / `_accept` / `_connect` |
| `Memcpy` | `_memcpy` | `Getsockname` | `_getsockname` |
| `Openat` / `Read` / `Write` / `Close` | `_openat` / `_read` / `_write` / `_close` | `Sendto` / `Recvfrom` | `_sendto` / `_recvfrom` |
| `Fstat` / `Fstatat` / `Fcntl` | `_fstat` / `_fstatat` / `_fcntl` | `Poll` | `_poll` |
| `Pipe` | `_pipe` | `Kqueue` / `Kevent64` | `_kqueue` / `_kevent64` |
| `ClockGettime` | `_clock_gettime` | `PthreadCreate` / `PthreadJoin` / `PthreadDetach` | `_pthread_create` / `_pthread_join` / `_pthread_detach` |
| `Sysconf` | `_sysconf` | `PthreadMutex*`, `PthreadCond*` | `_pthread_mutex_*`, `_pthread_cond_*` |
| `CxaAtexit` | `___cxa_atexit` | | |

M5 minimum set (what the M4 golden programs need on Darwin): `Exit`, `Error`, `Mmap`,
`Munmap`, `Openat`, `Read`, `Write`, `Close`, `Fstat`, `Fstatat`, `ClockGettime`, `Sysconf`.
The rest belong to M8 (sockets, kqueue, threads).

### 5.4 Darwin-specific calling details

- Variadic calls: `fcntl` (`darwin_fcntl_variadic`, `src/aot_aarch64.rs:1903`) and `openat`
  (`darwin_openat_variadic`, `:1920`). The mode argument is passed in the variadic slot.
- `LC_MAIN` entry: `emit_darwin_lc_main_init_sp` (`:1942`) reads `argc` from `X0`, computes
  `argv` size, and aligns SP to 16. Dyld passes `argc` in `X0`.
- Runtime stubs for exit and errno: `emit_darwin_runtime_stubs` (`:1972`).
- `darwin_*` constants: section 2, `src/aot_macos.rs:88`-`:131`.
- Errno numbers differ from Linux: use `darwin_errno_to_portable` (`:153`), not raw values.

## 6. Shared library (`.dylib`, M7 scope, listed for completeness)

- `MH_DYLIB`, `LC_ID_DYLIB`, no `LC_MAIN`, exports via `LC_DYLD_INFO_ONLY` export trie.
- `dso_header_relocs` (`:954`): `adrp` references to `&__mh_dylib_header` (offset 0 of
  `__TEXT`), needed for `___cxa_atexit` on `dlclose`.
- `shared_pool_relocs` (`:952`): references to the 64-byte aligned shared-context pool in `__DATA`.
- `exec_seg_flags = 0` (`:911`).

## 7. Rust functions to mirror (M5)

1. `build_macho64_image` (`src/aot_macos.rs:1035`-`:1587`), split into: layout (`:1086`-`:1171`),
   load commands (`:1255`-`:1460`), payload write (`:1460`-`:1587`).
2. `build_adhoc_code_signature` (`:853`) and `compute_codesig_blob_size` (`:840`).
3. `sha256_digest`, `sha256_compress`, constants (`:472`-`:641`).
4. `build_bind_info` (`:678`), `push_uleb128` (`:642`), `read_uleb128` (`:656`).
5. `build_export_trie`, `insert_export_symbol` (`:715`-`:786`), `ExportTrieNode` (`:710`).
6. `write_lc_dylib` (`:972`), `write_lc_path_cmd` (`:995`), `write_fixed_16` (`:961`),
   `derive_deterministic_uuid` (`:1008`).
7. Darwin symbol and errno tables: `DarwinSym` (`:344`), `macho_name` (`:391`),
   `DARWIN_ERRNO_TABLE` (`:206`), `darwin_errno_to_portable` (`:153`).
8. `map_soname_to_darwin_dylib` (`:444`) for `RLFF` imports (M7).
9. In `src/aot_aarch64.rs`: `darwin_call` (`:1878`), `darwin_call_errno_neg` (`:1888`),
   `darwin_call_translate_errno_w0` (`:1896`), `darwin_fcntl_variadic` (`:1903`),
   `darwin_openat_variadic` (`:1920`), `emit_darwin_lc_main_init_sp` (`:1942`),
   `emit_darwin_runtime_stubs` (`:1972`), and the `is_macos` branches in the Sys emitters.

The validator (`:1588`-`:2169`) is used by the Rust tests. Porting it is optional for M5.
Use it as an oracle in the Rul test suite, not as product code.

## 8. Size estimate (Rul lines)

Method: Rust line count per section times an assumed ratio of **0.25 to 0.35** Rul lines
per Rust line. The ratio is an assumption, not measured (see the aarch64 document, section 8).

| Section | Rust lines | Rul estimate |
|---|---|---|
| Constants and tables (`:1`-`:470`, excluding the errno table data) | ~470 | 80-120 |
| SHA-256 and ULEB (`:472`-`:677`) | ~205 | 60-80 |
| Bind and export trie (`:678`-`:839`) | ~160 | 45-60 |
| Code signature (`:840`-`:932`) | ~90 | 25-35 |
| `build_macho64_image` (`:933`-`:1587`) | ~655 | 180-230 |
| Darwin branches in `src/aot_aarch64.rs` (estimated, `is_macos` blocks) | ~1,500 | 380-530 |
| **Total M5 (without validator)** | ~3,080 | **~770-1,055** |

Validator (`:1588`-`:2169`, ~580 lines) adds about 150-200 Rul lines if ported.
Split across at least 2 files to respect the 1,500-line limit: container and signature in one
file, Darwin symbols and errno in another.

The Darwin-branch figure is an estimate. The `is_macos` occurrences (116) are spread through
the aarch64 file, so the exact size is unknown.

## 9. Unknowns that block implementation

1. Exact byte order of `CS_CodeDirectory` fields beyond version `0x20400` is taken from the Rust
   code and not checked against Apple's `cs_blobs.h` in this pass. Verify with `codesign -d -vvv`
   on CI (macos-latest).
2. Whether `dyld4` on macOS 14+ accepts the image without `LC_DATA_IN_CODE`, `LC_FUNCTION_STARTS`
   or `LC_DYLD_EXPORTS_TRIE`. The Rust side does not emit them. Source of truth is the CI run.
3. Whether the ad-hoc signature is accepted with `CS_LINKER_SIGNED` set in `flags` on every
   macOS version in the CI matrix. Not tested.
4. `DARWIN_ERRNO_TABLE` (`:206`) has 128 entries, but the exact mapping for entries above 90
   was not checked against `<sys/errno.h>`.
5. The M4 golden programs and the M5 CI job need a list of which Sys opcodes they call on
   Darwin. Not built in this pass.
6. `read_uleb128` and the export trie validator (`:1727`-`:1784`) are used by the Rust tests.
   Whether the Rul tests need them is not decided.
7. The Rust side calls `_mmap` with `fd` as a 32-bit value on Darwin. Whether `off_t` alignment
   (`mmap` offset) needs special handling for the arena file is not checked.
8. The ratio of Rul lines per Rust line (section 8 assumption).

## 10. Recommendation for the first M5 step

Write a red test that builds a `MH_EXECUTE` image with an empty `__text` containing `RET`, and
checks these fields with the Rust validator's logic: magic `0xFEED_FACF` at offset 0, cputype
`0x0100_000C` at offset 4, filetype 2 at offset 12, and `LC_CODE_SIGNATURE` as the last load
command. Before the signature code is written, first port `sha256_digest` alone and
test it against a known answer. The signature cannot be checked on Linux, so the first
signature check runs on `macos-latest`.
