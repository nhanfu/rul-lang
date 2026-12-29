# M4: AArch64 Linux backend in Rul

Status (2026-12-28): implemented in `rux/aarch64.rux` and `rux/a64/`. An opcode it does not know stops with `ERR unsupported opcode`.
Gate: `rux/check_aarch64.sh`; on x86_64 Linux it checks the structure of 28 images, and it runs them only on the target system.
The text below is the design from before the work. The Rust files it names were removed on 2026-12-20 (`75f5cd54`).
Source of truth: `src/aot_aarch64.rs` (18,668 lines), `src/aot.rs`.
Every `file:line` below was checked by grep or read in the worktree at `f08dc08`.
Milestone text: `doc/PLAN.md`, M4 ("A64 encoder, NEON lowering, ELF `e_machine = 183`.
Test on CI `ubuntu-24.04-arm`. Golden: behaviour only (stdout, stderr, exit code), not bytes").

## 1. Scope

In scope for M4 (static `ET_EXEC`, no FFI, no sockets, no channels, no tasks):

- A64 instruction encoder (`Arm64Asm` equivalent).
- Columnar NEON lowering (`v*.2d`, `fmla`, the `Ln`/`Exp` subroutines, the 8-lane `ReduceSum`).
- Scalar core: GPR and `d`-register allocation, `Call`/`Ret`, traps (exit codes 70..76).
- The Linux syscall subset the golden programs need (`read`, `write`, `openat`, `close`,
  `newfstatat`, `clock_gettime`, `exit_group`, `mmap`, `munmap`, `mremap`, `mprotect`).
- ELF writer with `e_machine = 183`.

Out of scope for M4 (these are M7 or M8 in PLAN.md):

- `ET_DYN` shared library output and the dynamic `ELF64` with `PT_INTERP` (`CAP_FFI`).
  Rust: `aot_aarch64.rs:10801` `prepare_aarch64_dynamic_elf64_prefix`, `:10915`
  `prepare_aarch64_shared_lib_elf64_prefix`, `:11042` `finalize_aarch64_shared_lib_elf64`,
  `:12209` `finalize_aarch64_dynamic_elf64`, `:12581` FFI bridge worker.
- Sockets, `epoll`, `eventfd`, channels, `SysCpuCount`, task spawn (`clone`). Rust:
  `aot_aarch64.rs:7331`-`:10570`.
- macOS branches (`asm.is_macos`, `darwin_call`). These are M5. Do not port them into M4.

## 2. Rust entry points and dispatch

| Item | Location |
|---|---|
| `AotTarget` enum (`AArch64Linux` variant at `:60`, doc: `EM_AARCH64 = 183`) | `src/aot.rs:56-69` |
| `AotTarget::host()` maps Linux arm64 to `AArch64Linux` | `src/aot.rs:71-` (arm arm `cfg(not(target_os = "macos"))`) |
| Dispatch for `AArch64Linux \| AArch64Macos` | `src/aot.rs:498` (compile), `:740` (shared lib) |
| Public static entry | `src/aot_aarch64.rs:2621` `compile_aarch64_to_elf64_bytes` |
| Shared-lib entry (M7) | `src/aot_aarch64.rs:2634` `compile_shared_lib_aarch64_elf64_bytes` |
| Columnar emitter | `src/aot_aarch64.rs:2725` `compile_aarch64_columnar` |
| Structured (scalar/control-flow) emitter | `src/aot_aarch64.rs:17596` `compile_aarch64_structured` |
| Structured unit emitter | `src/aot_aarch64.rs:13317` `sc_emit_unit_aarch64` |
| Columnar-func (per function) emitter | `src/aot_aarch64.rs:16238` `emit_sc_columnar_func_aarch64` |

Note: `compile_aarch64_structured` rejects any program with columnar arenas
(`aot_aarch64.rs:17607`-`:17609`). Programs that use both paths go through
`compile_aarch64_columnar`. The Rul port must keep this split.

## 3. ELF container (`e_machine = 183`)

### 3.1 Writer for static executables

`write_aarch64_elf64_headers` at `src/aot_aarch64.rs:2338`. Byte layout (all little-endian):

| Offset | Size | Field | Value | Source line |
|---|---|---|---|---|
| 0 | 4 | `e_ident[0..4]` | `7F 'E' 'L' 'F'` | `:2349` |
| 4 | 1 | `EI_CLASS` | 2 (ELFCLASS64) | `:2350` |
| 5 | 1 | `EI_DATA` | 1 (ELFDATA2LSB) | `:2351` |
| 6 | 1 | `EI_VERSION` | 1 | `:2352` |
| 7 | 1 | `EI_OSABI` | 0 | `:2353` |
| 8..16 | 8 | `EI_PAD` | zero | `:2354` |
| 16 | 2 | `e_type` | 2 (`ET_EXEC`) | `:2356` |
| 18 | 2 | `e_machine` | **183** (`EM_AARCH64`) | `:2357` |
| 20 | 4 | `e_version` | 1 | `:2358` |
| 24 | 8 | `e_entry` | `ELF_BASE_VADDR + code_offset` | `:2359` |
| 32 | 8 | `e_phoff` | 64 | `:2360` |
| 40 | 8 | `e_shoff` | 0 | `:2361` |
| 48 | 4 | `e_flags` | 0 | `:2362` |
| 52 | 2 | `e_ehsize` | 64 | `:2363` |
| 54 | 2 | `e_phentsize` | 56 | `:2364` |
| 56 | 2 | `e_phnum` | 1, or 2 with rodata | `:2365` |
| 58 | 2 | `e_shentsize` | 0 | `:2366` |
| 60 | 2 | `e_shnum` | 0 | `:2367` |
| 62 | 2 | `e_shstrndx` | 0 | `:2368` |

Program headers (`Elf64_Phdr`, 56 bytes each):

- `PT_LOAD` for `.text`: `p_flags = 5` (`PF_R|PF_X`), `p_offset = code_offset`,
  `p_vaddr = p_paddr = entry_vaddr`, `p_filesz = p_memsz = machine_code_bytes`,
  `p_align = 0x10000` (`A64_ELF_PAGE_ALIGN`, `aot_aarch64.rs:113`). Lines `:2370`-`:2380`.
- Optional `PT_LOAD` for read-only data: `p_flags = 4` (`PF_R`, no execute), lines `:2384`-`:2392`.

Base address `ELF_BASE_VADDR = 0x0040_0000` (`src/aot.rs:46`). `ELF_EHDR_SIZE = 64`
(`:48`), `ELF_PHDR_SIZE = 56` (`:50`). `ELF_CODE_OFFSET = 120` (`:52`) is only correct for one
program header. With two, the caller must pass the real `code_offset`.

### 3.2 Writers for dynamic and shared objects (not M4)

- Shared object: `aot_aarch64.rs:11168` writes `e_machine` = 183 with `ET_DYN = 3`
  (comment at `:11162`), `e_entry = 0` at `:11170`.
- Dynamic executable: `aot_aarch64.rs:12290` writes `e_machine` = 183, `e_entry` at `:12292`.
  The `e_type` written there is **unknown** (not read in this pass).

### 3.3 Other ELF constants

- Linux AArch64 syscall numbers (generic table, not x86): `aot_aarch64.rs:73`-`:104`.
  Examples: `SYS_OPENAT = 56`, `SYS_READ = 63`, `SYS_WRITE = 64`, `SYS_EXIT = 93`,
  `SYS_EXIT_GROUP = 94`, `SYS_CLOCK_GETTIME = 113`, `SYS_NEWFSTATAT = 79`, `SYS_MMAP = 222`.
- Interpreter string for dynamic ELF: `/lib/ld-linux-aarch64.so.1` (`:115`). Not used in M4.
- Relocation type `R_AARCH64_GLOB_DAT = 1025` (`:117`). Not used in M4.
- Syscall instruction: `svc0()` (`:363`) emits `0xD400_0001` (`SVC #0`). Used 59 times.

## 4. A64 instruction encodings

All encodings below are read from `Arm64Asm` in `src/aot_aarch64.rs` (struct at `:319`).
Register numbers are 5-bit fields; `rd`/`rn`/`rm` are masked with `& 31`.

### 4.1 Control flow and system

| Instruction | Constant / formula | Line |
|---|---|---|
| `RET` (X30) | `0xD65F_03C0` | `:358` |
| `SVC #0` | `0xD400_0001` | `:364` |
| `BR Xn` | `0xD61F_0000 \| rn<<5` | `:368` |
| `BLR Xn` | `0xD63F_0000 \| rn<<5` | `:373` |
| `B` (placeholder, patched) | `0x1400_0000` | `:379` |
| `BL` (placeholder, patched) | `0x9400_0000` | `:387` |
| `B.cond` / `CBZ` / `CBNZ` | placeholders, patched by `patch_b`, `patch_b_cond` (`:462`, `:466`) | `:395`-`:415` |
| `DMB ISH` | barrier | `:1443` |
| `YIELD` | hint | `:1449` |
| `CLREX` | | `:1455` |

Patching: `patch_b_in_buf` (`:2213`) and `patch_b_cond_in_buf` (`:2242`) rewrite the imm26 / imm19
fields. Forward/backward resolution uses `b_to` / `b_cond_to` (`:418`, `:424`).

### 4.2 Moves and integer ALU

| Instruction | Constant | Line |
|---|---|---|
| `MOVZ Xd, #imm16, LSL #hw*16` | `0xD280_0000 \| hw<<21 \| imm16<<5 \| rd` | `:482` |
| `MOVN` / `MOVK` | | `:489`, `:496` |
| `mov_imm64` (`MOVZ` plus `MOVK` chain) | | `:503` |
| `ADD Xd, Xn, Xm` (shifted reg) | `0x8B00_0000` base | `:658` |
| `SUB`, `SUBS`, `CMP` (SUBS xzr) | | `:680`-`:703` |
| `MUL`, `MSUB`, `SDIV`, `UDIV` | | `:801`-`:833` |
| `AND`, `ORR`, `EOR`, `BIC` (register) | | `:843`-`:730` |
| `LSL`/`LSR`/`ASR` imm and reg | | `:934`-`:1000` |
| `CSEL`, `CSET`, `CSETM` | | `:1006`-`:1030` |
| `ADR`/`ADRP+ADD` placeholder | | `:472` |

### 4.3 Loads and stores

Unsigned-offset forms. When the offset is misaligned or exceeds the 12-bit scaled range,
the assembler falls back to a computed address through `X14` (the scratch register).

| Instruction | Base | Scale | Line |
|---|---|---|---|
| `LDR Xt, [Xn, #off]` | `0xF940_0000` | 8 | `:1096` |
| `STR Xt, [Xn, #off]` | `0xF900_0000` | 8 | `:1107` |
| `LDR Dt, [Xn, #off]` | `0xFD40_0000` | 8 | `:1118` |
| `STR Dt, [Xn, #off]` | | 8 | `:1129` |
| `LDR Qt, [Xn, #off]` | `0x3DC0_0000` | 16 | `:1140` |
| `STR Qt, [Xn, #off]` | `0x3D80_0000` | 16 | `:1151` |
| `LDR Wt`, `STR Wt`, `LDRB`, `LDRH`, `LDRSW` | | 4/1/2 | `:1307`-`:1371` |

Register-offset forms (`LSL #3` for 64-bit): `ldr_x_reg_lsl3` (`:1193`),
`str_x_reg_lsl3` (`:1203`), `ldr_d_reg_lsl3` (`:1275`), `str_d_reg_lsl3` (`:1285`).

Pairs: `STP` pre-index `0xA980_0000` (`stp_pre`, `:1032`); `LDP Q` post-index `0xACC0_0000`
(`ldp_q_post`, `:1084`); `STP Q` pre-index (`:1071`).

Atomics (for M8, not M4): `LDAR`/`STLR`/`LDAXR`/`STLXR` at `:1385`-`:1440`.

### 4.4 Scalar floating point (`d` registers)

| Instruction | Line |
|---|---|
| `FMOV Dd, Dn` / `FMOV Dd, Xn` / `FMOV Xd, Dn` | `:1462`, `:1469`, `:1474` |
| `FADD`, `FSUB`, `FMUL`, `FDIV` (scalar `d`) | `:1479`, `:1489`, `:1499`, `:1509`. `FADD d` encodes `0x1E60_2800` base (`:1480`). |
| `FMADD` | `:1520` |
| `FABS`, `FSQRT`, `FRINTM`, `FRINTP`, `FRINTZ` | `:1531`-`:1551` |
| `FMAXNM`, `FMINNM` | `:1556`, `:1566` |
| `FCMP`, `FCMP #0`, `FCSEL` | `:1576`, `:1581`, `:1586` |
| `SCVTF`, `UCVTF`, `FCVTZS` | `:1597`, `:1602`, `:1607`, `:1612` |

### 4.5 NEON (`v*.2d`, 128-bit)

| Instruction | Base encoding | Line |
|---|---|---|
| `DUP Vd.2D, Xn` | `0x4E08_0C00` | `:1640` |
| `DUP Vd.2D, Vn.D[0]` | `0x4E08_0400` | `:1645` |
| `INS Vd.D[lane], Xn` | | `:1650` |
| `UMOV Xd, Vn.D[lane]` | | `:1656` |
| `FADD Vd.2D` | `0x4E60_D400` | `:1662` |
| `FSUB`, `FMUL`, `FDIV` (`.2D`) | | `:1672`-`:1692` |
| `FMLA Vd.2D, Vn.2D, Vm.2D` | `0x4E60_CC00` | `:1703` |
| `FABS`, `FSQRT`, `FRINTM`, `FRINTP`, `FRINTN` (`.2D`) | | `:1713`-`:1733` |
| `FMAXNM`, `FMINNM` (`.2D`) | | `:1738`, `:1748` |
| `FADDP Dd, Vn.2D` (pairwise) | `0x7E70_D800` | `:1758` |
| `FMAXNMP Dd, Vn.2D` | `0x7E70_C800` | `:1763` |
| `FMINNMP Dd, Vn.2D` | | `:1768` |
| `FCMGT`, `FCMEQ`, `FCMGE` (`.2D`) | | `:1773`-`:1793` |
| `AND`, `BIC`, `ORR`, `BSL`, `BIT`, `BIF` (`.16B`) | | `:1803`-`:1853` |
| `USHR`, `SHL` (`.2D`) | | `:1863`, `:1869` |
| `MOV Vd.16B, Vn.16B` | | `:1633` |

Vector register use in the columnar code: `v0`..`v3` scratch in the `Ln`/`Exp` subroutines,
`v4`..`v27` allocatable (`A64_ALLOC_FP_MASK = 0x0FFF_FFF0`, `:299`, which covers `v4..=v27`),
`v28`..`v31` hold the 8-lane `ReduceSum` accumulators in the vector loop (`:3007`-`:3010`).

## 5. NEON lowering

### 5.1 Frame and node slots

Columnar frame layout (comment at `src/aot_aarch64.rs:2661`-`:2675`, helpers `col_node_off` `:2661`,
`col_red_acc_off` `:2677`):

- `[sp + 0 .. 128)`: `struct stat` buffer for `newfstatat`; `[sp + 0]` also holds the stdout slot.
- `[sp + 128]`: NUL byte for `AT_EMPTY_PATH`.
- `[sp + 144 + idx*16]`: 16-byte SSA slot for node `idx` (2 x f64 `q`, or scalar `d` in the low lane).
- `[sp + 144 + node_count*16 + red_k*64 + lane*8]`: 64-byte accumulator (8 x f64) per reduction.

Register roles in the emitted loop (read from `:3030`-`:3062`, `:3600`-`:3640`):

- `x19`: arena base pointer (`mmap` result, `:2896`).
- `x20`: element index `i` in the loop.
- `x22`: running count for the canonical accumulator index (`x22 & 7`, `:3574`).
- `x9`, `x10`: address scratch.
- `x14`: large-offset scratch in the load/store helpers.
- `x16`: `ADRP` base for `__const` tables.
- `x27`: call-depth/stack-unit budget (`A64_ALLOC_GPR_MASK` setup, `:293`-`:297`).
- `x28`: shared metadata pointer (`A64_*_OFF` constants at `:123`-`:144`).

Note: the whole arena-load fast path is `ADD X9, X19, X20 << 3` followed by `LDR Q`
(`:3036`-`:3055`). For a non-zero arena base offset it first adds `arena_off` from
`arena_byte_offsets` (`:3043`-`:3050`).

### 5.2 Arena nodes

Opcodes handled with the same code (`:3036`): `ArenaInput`, `ArenaSlice`. `ArenaMutate` and
`FilterCompact` are handled at `:3062`. `col_metas[idx].origin_arena` decides which arena's
byte offset is used (`:3042`). The arena data file is `argv[1]`, mapped read-only with
`mmap(NULL, total_arena_bytes, PROT_READ, MAP_PRIVATE, fd, 0)`: Linux `SYS_mmap` at
`:2884`-`:2886` (the `_mmap` call at `:2833` is the macOS branch). Size check on Linux:
`newfstatat(fd, "", sp, AT_EMPTY_PATH)` at `:2861`, compare `st_size` at `[sp + 48]`
(`:2874`-`:2879`). Short file exits with **66** (`sys_exit_group(66)`, `:2882`).

Note: the x86 backend contract (per the comment at `:2862`) is that a short arena file exits 66.
Golden tests must expect 66 for a truncated arena file.

### 5.3 Reduction (`ReduceSum`, `Max`, `Min`)

- Vector loop: each iteration adds 8 f64 lanes (4 `q` registers, `v28`..`v31`) into the
  accumulator set. Final stores at `:3388`-`:3392`.
- Scalar tail: element `i` goes to `acc[i & 7]`, implemented by `and_low_bits(X9, X22, 3)`
  (`:3575`) and an indexed store.
- Post-loop fold for `Sum` (`:3617`-`:3630`) is the exact tree
  `(((a0+a1)+(a2+a3))+(a4+a5))+(a6+a7)`, emitted with `faddp_d_v2d` + `fadd_d`.
  This must match `stencil_reduce_sum_f64x8` (comment `:3613`). **Bit-for-bit match is required**
  (PLAN.md "Open risks").
- `Max`/`Min` fold with `fmaxnmp`/`fminnmp` then `fmaxnm`/`fminnm` (`:3631`-`:3640`).

### 5.4 `Ln` and `Exp`

- Shared subroutines, `v0.2d -> v0.2d`: `emit_neon_ln_subroutine` at `src/aot_aarch64.rs:2441`,
  `emit_neon_exp_subroutine` at `:2537`.
- Constants live in a 64-byte-aligned read-only table appended by `append_math_const_table`
  (`:2414`), indexed by `neon_math_const_off(slot_idx)` (`:2402`, slots `2..=37`).
  Constant names used: `MATH_LG1`..`MATH_LG7`, `MATH_LN2_HI`, `MATH_LN2_LO`, `MATH_TWO52_BITS`,
  `MATH_EXP_CLAMP_LO`, `MATH_EXP_CLAMP_HI`, and others (grep `MATH_` in the file).
- The polynomial uses `fmla_v2d` in a Horner chain (`:2489`-`:2499`).

Unknown (see section 9): the exact list and bit patterns of the `MATH_*` constants were not
copied. Read `append_math_const_table` in full before porting.

### 5.5 Scalar core

- Register allocation: linear scan over GPR set `A64_ALL_GPRS_ORDER` (`:290`), caller-saved
  mask `:293`, callee-saved set `[x19..x26]` (`:288`).
- FP allocation: `d4..d27` (`A64_ALLOC_FP_MASK`).
- Trap exit codes: `AOT_EXIT_CONTRACT_FAILED = 70` through `AOT_EXIT_INDIRECT_CALL_OOB = 76`
  (`src/aot.rs:199`-`:211`). Trap stubs: `emit_a64_error_stubs` at `:5439`.
- Stack: 16-byte alignment, private guarded `mmap` stack (`emit_a64_task_*` for tasks is M8).
- `SysExit`: `emit_a64_sys_exit_clamped` (`:7314`) clamps the code to `0..=63`
  (`cmp`/`csel` at `:7315`-`:7321`), then `exit_group`. Use this clamp in M4.

## 6. Syscall lowering for the M4 subset

Each opcode maps to one Rust emitter. M4 needs the Linux branch of each.

| Opcode | Rust emitter | Line |
|---|---|---|
| `SysArgc`, `SysArgv` | `emit_a64_sys_argc`, `emit_a64_sys_argv` | `:6108`, `:6117` |
| `SysOpenAt` | `emit_a64_sys_openat` | `:6209` |
| `SysRead` | `emit_a64_sys_read_body` | `:6393` |
| `SysWrite` | `emit_a64_sys_write_body` | `:6601` |
| `SysClose` | `emit_a64_sys_close_body` | `:6832` |
| `SysStat` (`newfstatat`) | `emit_a64_sys_stat` | `:7040` |
| `SysClockGettime` | `emit_a64_sys_clock_gettime` | `:7267` |
| `SysExit` | `emit_a64_sys_exit_clamped` | `:7314` |
| `mmap` helpers | `sys_mmap_anon_x1` (`:2058`), `sys_mremap_x0_x1_x2` (`:2105`), `sys_munmap_x0_x1` (`:2139`) | |
| `emit_zero_mem`, `emit_write_all_stdout` | | `:2149`, `:2169` |

Linux raw syscalls: `svc0()` after `x8 = SYS_*` (e.g. `sys_exit_group` at `:2033`).
On the M4 path there is no libc and no `PT_INTERP`.

The `read`/`write` bodies use the virtual FD table (`A64_VFD_*`, `:186`-`:196`, table at
`A64_VFD_TABLE_OFF = 8192` `:142`). Only stdin/stdout/stderr and file FDs are needed for M4.
The M4 golden programs must be checked against this subset. Unknown: which opcodes they use
(section 9).

## 7. Rust functions to mirror (M4, Linux only)

Grouped by responsibility. Line numbers are in `src/aot_aarch64.rs`.

1. Encoder: `struct Arm64Asm` (`:319`) and all `impl` methods in `:331`-`:1880`.
2. Patching: `patch_b_in_buf` (`:2213`), `patch_b_cond_in_buf` (`:2242`), `patch_adrp_add_vaddr` (`:2291`).
3. ELF static writer: `write_aarch64_elf64_headers` (`:2338`), `align_up_64k` (`:2280`),
   `a64_next_seg_vaddr` (`:2287`), `page_align_u64` (`:199`).
4. NEON math: `append_math_const_table` (`:2414`), `neon_math_const_off` (`:2402`),
   `emit_neon_ln_subroutine` (`:2441`), `emit_neon_exp_subroutine` (`:2537`).
5. Columnar: `compile_aarch64_columnar` (`:2725`) and helpers `col_node_off` (`:2661`),
   `col_red_acc_off` (`:2677`), `neon_free_if_dying` (`:2690`), `neon_alloc_v_slot` (`:2708`).
6. Scalar emitters: `emit_a64_int_div_rem` (`:4292`), `emit_a64_cast` (`:4336`),
   `emit_a64_int_cmp` (`:4422`), `emit_a64_int_binary` (`:4464`), `emit_a64_shift` (`:4532`),
   `a64_load_home_gpr` (`:4169`), `a64_store_gpr_home` (`:4181`),
   `emit_parallel_gpr_moves_a64` (`:4249`), `emit_a64_region_startup` (`:5059`).
7. Structured: `sc_emit_unit_aarch64` (`:13317`), `emit_sc_columnar_func_aarch64` (`:16238`),
   `emit_a64_col_scalar_node` (`:15972`), `compile_aarch64_structured` (`:17596`).
8. Syscalls (M4 subset): `:6108`-`:7330` as in section 6.
9. Traps: `emit_a64_error_stubs` (`:5439`).

Not to mirror in M4: `:7331`-`:12580` (sockets, epoll, channels, tasks, shared libs, FFI),
and all `darwin_*` functions in `:1878`-`:2170`.

Note: `src/aot_aarch64.rs` is 18,668 lines. Rul has a 1,500-line limit per file (memory note
`feedback-file-size-limit`). The port must be split into at least 4 modules, for example
`a64_enc.rul` (encoder), `a64_elf.rul` (headers), `a64_neon.rul` (math and columnar),
`a64_sys.rul` (syscalls), `a64_scalar.rul` (structured).

## 8. Size estimate (Rul lines)

Method: Rust line count per section, times an assumed ratio of Rul lines per Rust line of
**0.25 to 0.35**. This ratio is an assumption. It has not been measured. Calibrate it against
`rux/x64.rul` (2,606 lines) once the M3 Rust-side x86 emitter size is counted.

| Section | Rust lines | Rul estimate |
|---|---|---|
| Encoder (`:319`-`:2212`) | 1,894 | 500-650 |
| ELF static writer and constants (`:73`-`:200`, `:2280`-`:2400`) | ~250 | 60-90 |
| NEON math (`:2397`-`:2660`) | 264 | 70-100 |
| Columnar (`:2661`-`:3857`) | 1,197 | 300-420 |
| Scalar and structured (`:13317`-`:15909`, `:15972`-`:17596`, `:17596`-`:18668`) | ~5,300 | 1,300-1,850 |
| M4 syscall subset (`:6108`-`:7330`) | 1,223 | 300-430 |
| **Total M4** | ~10,100 | **2,500-3,500** |

Full aarch64 file (for comparison, includes M5-M8): 18,668 Rust lines, which would be about
4,700-6,500 Rul lines.

## 9. Unknowns that block implementation

1. The `e_type` value of the dynamic executable writer (`src/aot_aarch64.rs:12290` region).
   Not needed for M4, needed for M8.
2. Exact bit patterns of the `MATH_*` constants in `append_math_const_table` (`:2414`).
   Must be copied bit-exact; not read in this pass.
3. Which opcodes the M4 golden programs use. Check `rux/golden/x64` and `rux/golden/asm`
   before choosing the syscall subset.
4. Whether `ubuntu-24.04-arm` CI runners can run the static binary without a dynamic loader
   (expected yes, since M4 has no `PT_INTERP`). Not tested.
5. The ratio of Rul lines to Rust lines (section 8 assumption).
6. Whether `compile_aarch64_columnar` output must match the Rust output byte for byte for the
   column path. PLAN.md says golden is behavioural, so byte match is **not** required.
7. Whether the trap-to-exit-code mapping (70..76) needs the same `x27` budget behaviour as the
   x86 backend. Not compared in this pass.

## 10. Recommendation for M4 start

Do not start with the whole encoder. Start with a red test that emits a 3-instruction program
(`MOVZ x0, #7`; `MOVZ x8, #94`; `SVC #0`) through the Rul encoder and checks the 64-byte ELF
header bytes at offsets 16, 18 and 24 (`e_type`, `e_machine = 183`, `e_entry`). That covers
sections 3 and 4.2 only and needs no NEON.
