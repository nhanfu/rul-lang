# WebAssembly backend (`wasm.rux`)

Note: the Rust toolchain that recorded the goldens in `rux/golden/wasm` is not in this tree, and `regen.sh` is no longer in the tree (it is in git history). The sections below describe the port as it was made.

Status: new track, not part of the first self-hosting plan (`doc/PLAN.md` put wasm out of scope).
Added on request. W1 (scalar core) and W2 (fixed-size regions, SysWrite, SysExit) are done.

## What it does

`wasm.rux` reads one verified `.rl` image on stdin and writes a WebAssembly 1.0 binary module on
stdout. It follows the same structure as `rux/x64.rul`: it reads the image, checks the opcodes,
and stops with `ERR unsupported opcode <op> at node <index>` on stderr with exit code 2 for anything it
does not cover (`<op>` is 2 hex digits, `<index>` 8 hex digits, as in `x64.rul`).

Mapping:

- Every Rul function is a wasm function; its wasm index is its function id (the ids must follow the
  `Func` order, as in `x64.rul`). All parameters and results are i64; a void function returns 0 at the
  `End` (the `func_sig` witness `i64` is used for every function).
- Block, Loop, If, Else and End become wasm `block`, `loop`, `if`, `else` and `end`. Br and BrIf keep
  their depth (both count If as a label). Every wasm block is void: a value-producing End or Else stores
  its value into the header node's local before the wasm `end`, and the End node copies it after it.
- Every SSA node is an i64 wasm local at index `64 + <node index relative to its Func>`; every Rul local
  slot is a wasm local at index `<slot>`. Masks are 0 or 1 in an i64 local; conditions use `i64.ne 0`.
- Node operands are relative to the enclosing `Func` node (verified with `rul inspect`).
- Call args: `in_b` packs arg0 (low 16 bits) and arg1 (high 16 bits); arg2 and arg3 come from a
  preceding CallArg. Sentinel 0xFFFF means none.
- The entry (the `output` node) is exported as `main` and returns its i64 result.
- Sizes: section and body sizes are written as 5-byte padded LEB128 placeholders and patched afterwards,
  so the module is written in one pass. The output buffer is a fixed-size region with an explicit length.

## Supported opcodes

W1 (done): ConstI64 (0x05), LocalGet (0x06), LocalSet (0x07), Add (0x10), Sub (0x11), Mul (0x12),
BitAnd (0x2A), BitOr (0x2B), BitXor (0x2C), Shl (0x2D), ShrU (0x2E), ShrS (0x38), CmpGt (0x14),
CmpLt (0x18), CmpEq (0x19), CmpLtU (0x39), MaskAnd (0x25), MaskOr (0x26), MaskNot (0x28), Block (0x50),
Loop (0x51), If (0x52), Else (0x53), End (0x54), Br (0x55), BrIf (0x56), Func (0x57), Return (0x58),
Call (0x59), CallArg (0x5A).

W2 (done): Cast (0x29, to u8 masks, to i64 is a no-op), RegionLen (0x62), RegionLoad (0x63),
RegionStore (0x64) on fixed-size regions (`lo == hi`, role `plain`, elem `u8` or `i64`), SysWrite (0x74)
on fd 1 and 2 through WASI `fd_write`, SysExit (0x78, clamped to 0..63 as in the reference).
Out-of-bounds region access calls `proc_exit(71)`, as the reference traps with 71.

W3 (WP-wasm2 group 1, done): Div (0x13) and Rem (0x2F) on I64 and U8 (signed divide; U8 values are
never negative). Division by zero and `i64::MIN / -1` (or `% -1`) call `proc_exit(72)`, as the reference
traps with 72. Loop bounds: a Loop whose `proof_idx > 0` (`loop_bound`, the proof at index `proof_idx - 1`)
sets its fuel to `bound_hi` on entry; every Br or BrIf that targets it spends one unit, and the back-edge
with no fuel left calls `proc_exit(70)`. The fuel lives in the Loop node's own wasm local (`64 + rel`),
which no value uses. The control stack stores `rel * 4 + kind` (kind 1 = bounded loop), so a branch can
tell a bounded loop from a block. A program with `func_proof_base` (rule 14) is refused: this backend does not read proof
windows, so `proof=K` would name another line than the one vfy checked. U8 Add, Sub, Mul and Shl are masked to 8 bits (the reference wraps); U8
Shl and ShrU use the count `& 7` (I64 uses `& 63` through wasm).

W4 (WP-wasm2 group 2, done): SysArgc (0x70) and SysArgv (0x71) through `args_sizes_get` and `args_get`;
SysRead (0x73) and SysWrite (0x74) on stdin, stdout, stderr and file fds; SysOpenAt (0x72) and SysClose
(0x75); SysClockGettime (0x77) through `clock_time_get` (ids 0 and 1; any other id gives -22). Errors are
returned as the Linux `-errno` the reference returns: `fd_*` and `path_open` return a WASI errno, which the
module maps through a 256-byte table (`K_ERRTAB` in the translator, emitted as the data section at
`ERRTAB = 8336`).

Imports (indices): 0 fd_write, 1 proc_exit, 2 fd_read, 3 args_sizes_get, 4 args_get, 5 clock_time_get,
6 path_open, 7 fd_close. The module uses bulk memory (`memory.fill`) for zeroing regions; node 22 runs it. Rul function `f` is wasm function `f + 8`; function types 0..5 are the imports'
signatures and Rul function `f` has type `f + 6`.

Memory: `[0, 16)` WASI scratch (iovec, nread, out pointers); `TBL = 16` is the VFD table, 8 bytes per VFD
number `v` (`16 + 8 * v`, `3 <= v < 1024`), holding the WASI fd (0 when free); `TMP = 8208` holds 10 i64
temporaries; `ERRTAB = 8336` the errno table; `TRAPIOV = 8592` eight iovecs and then the texts of the lines `trap NN: ...`; the
regions start after them. The last function of the module is `trap(code)`: every trap calls it, it writes the line of
the code to stderr with `fd_write` and then calls `proc_exit(code)`. The argv pointers and strings are
placed past the end of memory with `memory.grow` at each SysArgv call.

Known deviations: `path_open` has no mode argument, so files created by the program get the harness
default mode (0o666 and the umask) instead of the mode the program passes. Absolute paths are refused by
the WASI preopen (ENOTCAPABLE, reported as -1), where the reference opens them. Clock values differ (not
comparable). SysStat (0x76) is W8.

W5 (WP-wasm2 group 3, done): growable regions. RegionNew (0x60) sets the length and zeroes the region,
RegionGrow (0x61) adds to the length and zeroes the new elements; both trap with exit 74 outside the
declared `[lo, hi]` range, as the reference does. RegionLen (0x62), RegionLoad and RegionStore check
against the runtime length. A region whose `lo` differs from `hi` keeps its length in an 8-byte cell
placed before the region data; a fixed region keeps its length as a constant. `u8:input` regions are
pre-filled from stdin before the entry function runs (exit 74 when stdin is longer than `hi`), and
`u8:output` regions replace the result on a normal return: the module writes the region's bytes to
stdout. A normal return with no output region writes the 8-byte little-endian result, as the native
binary does. SysExit does not flush.

W6 (WP-wasm2 group 4, done): BrTable (0x5B) becomes a wasm `br_table` whose labels are the depths from the
br_table spec in const_data; the selector is clamped to the case count so out-of-range values take the
default. A target that is a bounded loop is refused (it needs a fuel check per target). CallIndirect (0x5C)
uses table 0, a funcref table and an active element segment holding the call_table entries (`fid + 8`);
the callee type is the first entry's type. An index outside the table exits 76, as the native binary does.
Only table 0 and at most two call arguments are supported. ConstDataLen (0x08) and ConstDataLoad (0x09) read
a `data seg` copied into target memory by the data section; the element size is 8 bytes for an I64 lane,
otherwise 1 byte. ConstDataLoad checks its index at run time and exits 71 outside the segment, with or without a
`const_data_in_bounds` line, as the native binary does.

W7 (WP-wasm2 group 5, done): RegionFree (0x65) and RegionDrop (0x69) set the length to 0 (a fixed region
with `lo == hi == 0` is already empty, so nothing is emitted for it). RegionLease (0x66) and RegionEndLease
(0x67) do nothing at run time; the verifier checks the typestate. RegionMove (0x68) copies the source's
bytes into the destination with `memory.copy`, gives the destination the source's length and sets the
source length to 0. The verifier requires the destination min_len 0 and the source max_len no larger than
the destination's, so the copy always fits.

W8 (done): SysStat (0x76), both forms, through `path_filestat_get` and `fd_filestat_get`. A module that
uses it imports the two (indices 8 and 9, so Rul function `f` is wasm function `f + 10`), has two more
types before the types of the program, and has one more function after `trap`: the stat function, whose
bytes `statfn.py` assembles into the string `D_STAT`. A module without SysStat is the same as before.
Deviations, because WASI preview1 has no permission bits, uid or gid: the mode has the file type of the
host and the permissions 644 (755 for a directory, 777 for a link), and word 7 (`uid << 32 | gid`) is 0.
With it the front end `rux.rux` runs as a wasm module and writes the same text of itself as the native
one (the last case of `check_wasm.sh`).

W9 (done): f64, in `w/f64.rux`. A value is its bits in an i64 local, as on the native backends:
ConstF64, Add, Sub, Mul, Div, Sqrt, Min, Max, Abs, Floor, Ceil, SelectZero, the three compares, Cast from
an integer and to i64 or u8 (trap 73 on NaN or out of range), f64 regions, parameters and results. The
bits are those of the x86-64 backend, NaN included (an operation that gives a NaN gives the first NaN
operand, quiet, or else `0xFFF8000000000000`; Min and Max give the second operand when the compare is
false). Only the scalar lane `f64x1`. Before this step a Cast between i64 and f64 was taken as a copy of
the bits, so a program with f64 and no f64 constant got a wrong result instead of a refusal.

Not yet (remaining): sockets, channels, tasks, FFI, f32, vector and column opcodes, c_export and shared
libraries.

## In a browser (`web/host.js`)

`web/host.js` gives a module the same WASI imports in a page: standard input, arguments, a file system
held in memory (paths below the program's directory only) and the exit code. `ruxRun(bytes, options)` is
its one function; it uses only WebAssembly, TextEncoder and typed arrays. `check_wasm.sh` runs every
program that `run.js` runs through it too, under node (`web/run_host.js`); a headless browser has not run it.

## Tests

```sh
rux/wasm/check_wasm.sh                 # RUL=... NODE=... to override the tools
```

The script builds `wasm.rux` with `rul build`, then for each `tests/*.rul` builds the `.rl` image and runs
the backend. `w1_*` programs (no I/O, `cap NONE` or `DIVERGE`) must return the same i64 as
`rul run` prints as `Output_i64`. The node harness `run.js` runs the module with
`WebAssembly.Module`; with `--result` it prints `Output_i64=<n>`.

Harness: `run.js` provides a minimal WASI preview1 import object written by hand (`fd_write`, `fd_read`,
`fd_close`, `path_open`, `clock_time_get`, `proc_exit`, `args_*`, `environ_*`) because no npm package is
available (`node:wasi` was not used). It preopens the current directory as fd 3 and hands out fds from 4.
A test may have `<name>.args` (program arguments, one line) and `<name>.stdin` (standard input); both the
native binary and the node run get them.
`proc_exit` is thrown as an exception and turned into the process exit code. The module imports only
`fd_write` and `proc_exit` (indices 0 and 1; Rul function `f` is wasm function `f + 2`) and exports
`main` and `memory`.

`w3_*` programs are value tests like `w1_*`. Every other program (`w2_*`, `w3x_*`, ...) is compared on
stdout and exit code with the native binary from `rul build`; the `w3x_*` tests end with `SysExit` and
cover the trap exit codes (72, 70).

## Known behaviour of the reference

A `cap STDIO` program that returns normally makes the native AOT binary append the i64 result as 8
little-endian bytes to stdout (see the `io` golden outputs). A program that ends with `SysExit` writes
no such bytes. The W2 tests therefore all end with `SysExit`. `wasm.rux` ends with `SysExit 0`, so the
module it writes is exact. The backend emits the 8 result bytes on a normal return (W5 of `doc/design/rux-site.md`,
checked 2027-01-02). Writing to a growable region with SysWrite is not used by the tests.

## Check status (WP-wasm, P9)

`rux/wasm/check_wasm.sh` builds the backend and the test images with the selfhost toolchain
(no Rust) and compares each run with the Rust oracle goldens in `rux/golden/wasm`
(recorded by `rux/golden/wasm/regen.sh` from `target/release/rul` only). Result: 50 same,
0 different, 0 not ported.

Not covered yet: the vector and columnar opcodes; channels, tasks, sockets and FFI (not
in the wasm backend). There is no Rust oracle for wasm bytes, so the golden set compares behaviour
(stdout, exit code, `rul run` result), not bytes.
