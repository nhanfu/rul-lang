# Self-hosting

The Rul compiler is being ported to Rul one part at a time. The Rust compiler stays the
reference: each ported part must produce the same bytes as its Rust counterpart.

| Part | Rul source | Rust reference | Check |
|------|------------|----------------|-------|
| `.rl` reader | `rl_reader.rux` | `RulProgram::from_rl_bytes` in `src/bytecode.rs` | `tests/selfhost_rl_reader.rs` |
| x86_64 Linux backend | `x64.rux` | `src/aot.rs` (behaviour of the built binaries) | `rux/check_x64.sh` |
| `.rul` assembler | `asm.rux` (`asm/opcodes.txt` lists the opcodes) | `src/transpiler.rs` (`rul build` packing) | `rux/check_asm.sh` |
| Verifier | `vfy.rux` | `verify_program` in `src/verifier.rs` | `rux/check_vfy.sh` |
| `rul` command | `cli.rux` (Rux source, hand maintained) | `src/bin/rul.rs` (`main`) | `rux/check_cli.sh` |
| `rul-bench` command | `cli.rux` built with `const BENCH = 1` | `src/bin/rul_bench.rs` | `rux/check_bench.sh` |

With the assembler, the verifier and the backend in Rul, `rux/bootstrap.sh` builds all
three from source with no Rust at all (see the end of this file).

## `.rl` reader

`rl_reader.rux` reads one `.rl` image on stdin, checks it in the same order as the Rust
reader, and prints either a dump of the decoded program (exit code 0) or the first error
(`ERR <Variant> [values]`, exit code 1). The dump format is described at the top of the file.

```sh
rux/build/ruxc rux/rl_reader.rux build/rl_reader
rux/build/rl_reader < some_program.rl
sh rux/check_reader.sh
```

The Rust test `tests/selfhost_rl_reader.rs` still reads the removed `rl_reader.rul`; it goes
with the Rust tree.

The test builds the reader with the Rust AOT backend and runs it on about 66,500 images:
every `stdlib/*.rul` module, the reader itself, a few hand-written programs, 60 random valid
images, and systematic and random corruptions of all of them. Stdout and exit code must match
the Rust reader exactly. Every error variant the reader can return is covered.

Size: the reader logic is 373 Rul lines for 342 Rust lines (the 110-line `Opcode::from_u8`
match becomes a 256-byte table). With declarations, data and the dump printer the file has
742 code lines.

## x86_64 Linux backend

`x64.rul` reads one verified `.rl` image on stdin and writes a static ELF64 executable on
stdout. It is a simple, non-optimizing code generator: every value and local lives in a stack
slot, and each node loads its operands, computes, and stores its result. It covers the
scalar core (i64, u8 and mask values; locals; Block, Loop, If, Else, Br, BrIf; functions and
calls; growable regions; constant data; SysRead, SysWrite, SysExit, SysArgc, SysArgv,
SysOpenAt, SysClose, SysStat, SysClockGettime). It also covers BrTable (inline jump table), CallIndirect (through a call table) and
RegionMove, with the same trap exit codes as the Rust AOT backend (70 loop bound, 71 bounds, 72 division,
74 region allocation, 75 call depth or stack budget, 76 call_indirect index). It also covers columnar programs (f64
arenas with no functions): the binary maps the data file named by its first argument, runs
an AVX2 loop of 4 lanes plus a scalar tail over the arena nodes (arithmetic, compares,
masks, Fma, Sqrt, Floor, Ceil, Ln, Exp, FilterCompact, Gather, reductions, ArenaSlice,
ArenaMutate, RingEnqueue, AssertContract) and writes the 8-byte f64 result, with the same exit
codes as Rust (64 no argument, 66 bad file, 70 contract, 71 gather index). Any other opcode
stops with `ERR unsupported opcode <op> at node <index>` and exit code 2.

```sh
target/release/rul build rux/x64.rul        # stage 0, built by the Rust compiler
./build/x64 < build/some_program.rl > some_program && chmod +x some_program
rux/check_x64.sh                            # fixpoint + behaviour checks
```

`check_x64.sh` needs only an existing `rul` binary, no Rust build. It checks that the backend
compiles its own `.rl` to a fixpoint (stage 1 and stage 2 binaries are byte-identical), then
runs every program in `rux/tests/x64` (with several argument lists), every program in
`rux/tests/col` (with each data file there, a missing file and no argument) and the
`perf`/`bench`/`examples` corpus both ways and compares stdout, stderr and exit code.
Current result: 233 runs identical, 0 different; 23 runs of 14 programs use opcodes or directives
not covered yet (13 `tools/bench/rul50` programs: the `chan` and `ffi` directives, TaskSpawn, ConstF64 in
scalar code and opcode 79; and `rux/tests/col/slices.rul`: RingEnqueue).
Binaries from this backend run about 2x slower than Rust AOT binaries on the reader and the
backend itself.

The system calls other than SysExit, SysArgc and SysArgv go through small runtime routines
that every executable carries: `rt/sys.S` is their assembly source and `rt/blob.py` turns it
into the `K_RTSYS` byte string and the `RTE_*` entry offsets in `x64.rul` (the checked-in
bytes are what the backend uses; GNU `as` is needed only to change the routines). They give
the same results as the Rust AOT runtime, error codes included: per-program virtual file
descriptors (1024 entries), capability checks (`FS_READ`, `FS_WRITE`, `STDIO`, `NET`), path
copy and checks, `EINTR` retry. `tests/x64/files*.rul` cover the normal and error paths under
four capability masks.

`x64.rul` declares its functions with explicit ids that must follow the order of the `Func`
definitions; after adding a function, `python3 rux/renumber.py rux/x64.rul` fixes
the ids.

## `.rul` assembler

`asm.rul` reads one `.rul` source on stdin and writes the `.rl` image on stdout, byte for byte
the image that `rul build` packs (assembly only: the verifier is a separate pass, not ported
yet). Errors print `ERR line <n>: <message>` on stderr with exit code 1.

The file is generated from the parts in `asm/` by `asm/gen.sh` (it adds the keyword and opcode
tables, the function table and local initialisation; see the script). The generated file is
checked in, so building it needs neither the script nor Python.

Supported: everything the selfhost sources and most of the corpus use (const, default, local,
cap, data segments, export/import, proof, func_region_effect, node lines, `%x = ...`, call
syntax, operand classes of every opcode, `arena`, and float constants correctly rounded like
Rust's `str::parse::<f64>`, up to 768 significant digits), and the `record`, `br_table` and
`call_table` directives. Not yet: `chan`, `ffi`, `c_export` and raw section directives.

```sh
rux/check_asm.sh rux/*.rul rux/tests/*/*.rul   # compare with the Rust packer
```

Current result: identical `.rl` for the selfhost files (the assembler included), the
`tests/col` programs, 474 float literals (edge cases and random ones) and 56 corpus files; the
other 17 corpus files stop with a clear `unsupported directive` error.

## Verifier

`vfy.rux` reads one `.rl` image on stdin and checks it like `verify_program` (the default
mode of `rul check` and `rul build`). When the image verifies it is copied unchanged to
stdout with exit code 0, so the verifier sits in a pipe between the assembler and the
backend. Otherwise the first error goes to stderr in the Rust format,
`verify error at node #<n>: <VerifyErrorKind as Debug>`, with exit code 1.

It covers the same scalar core as the backend: function programs and top-level programs
without arenas; i64, u8, mask and f64 scalars; locals; Block, Loop, If, Else, Br, BrIf; Func,
Call, CallArg, Return with FuncSig, region effect and proof window checks; region typestate
(new, grow, load, store, free, lease, end lease, move, drop) with index proofs; constant data
with segment and index proofs; link metadata (imports and exports); and SysArgc, SysArgv,
SysRead, SysWrite, SysExit, SysOpenAt, SysClose, SysStat, SysClockGettime with their
capability gates and CallArg forms. Anything else (arenas, columns,
BrTable, CallIndirect, other system calls, channels, tasks, FFI, export_meta) stops with
`ERR unsupported <what>` and exit code 2; a malformed image stops with exit code 3.

The source is `vfy.rux`, hand maintained since the cut-over (the Rul parts, `vfy/gen*.py` and `diag.txt` are in git history). `bootstrap.sh` lowers every `.rux` tool with the `rux` of the same stage before assembling it.

```sh
rux/check_vfy.sh      # compare verdicts with `rul check` on the corpus and on mutants
```

Current result: on the 60 corpus images the assembler can build, every verdict matches
`rul check` (45 accepted, 15 with the same error text); 7 use system calls outside the core.
On 1,880 random mutants of the accepted images (changed operands, types, opcodes, proofs,
capabilities, output node; hash recomputed) the verdict and the error text match in every
case.

## `rul` command

`cli.rux` is the `rul` command written in Rux (it replaced the generated `cli.rul`, which is in git history: the Rul parts and `cli/gen.py` are gone). The data groups `K_S*` hold the fixed texts (help, version, ...) and `const BENCH = 0` selects the `rul-bench` build (`sed` turns it into 1, see `bootstrap.sh`). The `rux` compiler lowers it; `ruxc cli.rux out` does both steps.

The driver does each command by running the other selfhost tools (`asm`, `vfy`, ...) from its
own directory through libc `system()`, with temporary files in `/tmp/rul-<pid>`. The bootstrap
compiles it to `build/rul`, next to the backends and tools it runs (`x64`, `x64w` for Windows,
`a64`, `a64m` for macOS, `opt`, `hdr`, `tier0`, `tier2`, `link`, `report_issue`; the
debugging tools inspect, graph, trace, autotune and decompile were removed). Ported so far: `help`, `version`, `check` and `verify` (text
and `--json`, `--module`, `--shared`), `build` and `compile` (`-O`, `--shared`, `--header`, `-o`,
`--target`), the usage errors of `new` and `init`. Every other command prints
`rul-selfhost: unsupported subcommand` and exits with code 2. When a backend cannot compile a
program yet (for example a columnar comparison on aarch64), `build` prints the backend's error
after `rul-selfhost: ` and exits with code 2. The verifier's repair hints (`[RUL-Exxx] hint:`)
are not printed yet.

`x64 --report` writes `avx2=0|1` on stderr, the AVX2 flag that `rul build` prints; for aarch64
the driver derives the SIMD flag from the image (one arena of 2 or more elements). The size of
the built file differs from the Rust backends, so `check_cli.sh` does not compare it.

```sh
sh rux/bootstrap.sh       # after changing rux/cli.rux
rux/build/rul check program.rul
```

The same driver built with `const BENCH = 1` is `build/rul-bench`, the port of the Rust
`rul-bench`: `version`, `inspect`, `trace`, `decompile`, `verify`, `pack`, `compile` and `exec-aot`
(which runs the executable with fork + execv, no shell), plus a default benchmark (no arguments,
`cli/8_bdef.rul`) and `--fuzz` (`cli/8_fuzz.rul`) written for the Rul toolchain: they time and fuzz
the Rul tools as processes where the Rust versions measure the Rust engine (`RUL_BENCH_QUICK=1`
shrinks the benchmark). `rux/check_bench.sh` compares it with the Rust `rul-bench` goldens in
`golden/bench` (recorded by `golden/bench/regen.sh`), and the benchmark and `--fuzz` runs with the
port's own goldens (`golden/bench/own`, `own_regen.sh`).

## Bootstrap without Rust

`seed/asm` and `seed/x64` are x86_64 Linux binaries of the assembler and the backend, built
by the tools themselves. `bootstrap.sh` builds the assembler, the verifier and the backend
from their Rul sources with the seeds (stage 1, not verified since the seeds have no
verifier), then again with the stage 1 tools (stage 2, every image verified by the stage 1
verifier) and with the stage 2 tools (stage 3), and checks that stage 2 and stage 3 are
identical. It also writes `build/ruxc`,
which compiles a program with the three tools (asm, then vfy, then x64):

```sh
rux/bootstrap.sh
rux/build/ruxc program.rul program && ./program
```

The seeds are a fixpoint: the bootstrap reproduces them byte for byte. To refresh them after a
change to `asm.rul` or `x64.rul`, run the bootstrap and copy `build/asm` and `build/x64` over
`seed/`. `ruxc` refuses any program the verifier rejects or cannot check yet.

`ruxc` keeps the obligations of each module of a `.rux` program in a cache, `$HOME/.cache/rux-oblig` or the directory that
`RUX_OBLIG_CACHE` names; an empty `RUX_OBLIG_CACHE` turns it off. The name of an entry is the hash of the `rux` binary, the arguments,
the module source and the path and content of every file the module uses. The proof kernel checks every entry again, but it does not
check that an entry belongs to the source, so only the user that runs `ruxc` may write the directory. Nothing removes old entries.
`check_oblig_cache.sh` tests the cache.

`check_arena.sh`, `check_arena_grow.sh` and `check_proof.sh` keep slow results in `$HOME/.cache/rux-gate`, or the directory that `RUX_GATE_CACHE`
names; an empty `RUX_GATE_CACHE` turns it off. The result of the Lean theorem check is named by the hash of the Lean sources and build
files; a program run (the Lean model, the library driver, each wrong library) by the hash of the program's bytes and of its input. Only
passing theorem checks and runs that end with 0 or 61 without stderr are kept. `check_proof.sh` keeps each changed copy of the compiler
that it builds, named by the hash of the four tools, the copy and the library files it uses. `check_run_cache.sh` tests the cache.

A `.rux` program is proved or `ruxc` fails. When the obligations of the program cannot be written (a statement the proof slice
does not support, for example), or for a `--shared` library, which gets no obligations, `ruxc` prints `NOT VERIFIED` and writes
nothing. `--allow-unverified` builds it anyway, with a warning and without run-time checks; it does not override a refusal by the
proof kernel (except in the second try below) or a byte narrowing that must be proved. A program that reads a `data` block, or that has a
`loop`, `switch`, `break` or `continue`, is tried a second time with `rux --oblig-data`; a `data` read keeps its index check. A program
with a `# proof_index` line gets `rux --oblig-jumps` instead: the same jumps, no `data` reads. `check_unverified.sh` and `check_jumps.sh` test this.

`ruxc` checks the modules side by side, one job per core, and reports them in the order of `rux --units`. For quick edit loops,
`ruxc --dev prog.rux out` writes no obligations and does not run the proof kernel. It prints a warning that the program is not
proved. Never use it for a release or a test that asks for a proof (`rux/check_dev.sh`).

The x86-64 code has no run-time safety checks, with or without a proof: no index, region length, call depth, call stack,
loop bound or function table check. A mistake that the proof did not catch reads or writes the wrong memory. `x64 --checks`
keeps the checks (trap 70, 71, 74, 76, 78), for comparing builds. Still checked: a failure of the system to give memory,
channel errors, `data` reads and the C-ABI arguments of a `--shared` export.

## Rux sources and the second seed

`rux` (the Rux compiler, `rux < x.rux > x.rul`) is written in Rux itself: the source is `rux/rux.rux`. Most other tools are Rux sources too (`cli`, `vfy`, `asm`, `x64`, `aarch64`, `tier0`, `tools/graph`, `tools/link`); the Rul-only ones are listed in `doc/design/rux-progress.md`. `bootstrap.sh` builds in three stages. `rux` goes first in every stage, because each `<tool>.rux` is lowered with the `rux` of the same stage before the stage assembler sees it:

- stage 1: `rux.rux` is lowered with the seed `rux/seed-rux/rux`; the other tools with `rux.s1`; asm and x64 come from `rux/seed`;
- stage 2: the same with the stage 1 tools (every image goes through `vfy.s1`);
- stage 3: the same with the stage 2 tools.

Stage 2 and stage 3 must be byte for byte the same for `rux`, `asm`, `vfy`, `x64` and `hdr`. `rux/seed/` (asm, x64) is not touched. `rux/seed-rux/rux` is a copy of a built `rux`; refresh it only when the language changes in a way the current `rux.rux` needs, by `cp rux/build/rux rux/seed-rux/rux` after a bootstrap that passes `rul test rux/tests/rux`. The `rul2rux` tool is still Rul (`tools/rul2rux/*.rul`, joined into `rul2rux.rul` by `python3 rux/tools/rul2rux/gen.py rux/tools/rul2rux rux/tools/rul2rux/rul2rux.rul r2`).

## Tests and gates

- `sh rux/check_all.sh [--all] [--quick] [-j N]` runs the bootstrap (not with `SKIP_BOOTSTRAP=1`), then `rul test` on each file of `rux/tests/rux` (one job per file, `-j N` at a time), then the default gates: `check_x64`, `check_x64_checked`, `check_traps`, `check_depth`, `check_jumps`, `check_modules`, `check_lines`, `check_proof` and `tests/shared/run.sh`. `--all` runs every gate script in place of these; `--quick` runs `bootstrap.sh --quick`. `GATE_TIMEOUT` (default 900 seconds) limits one gate. The exit code is 0 when all passed.
- `sh rux/bootstrap.sh --quick` builds the tools with the tools already in `rux/build`, in one stage: no seeds, and no check that two stages give the same bytes. Use it for work in progress; run the full bootstrap before a commit.
- `rux/tests/rux/*.rux` are the tests of the compiler: `rul test FILE` runs the `test "name" { .. }` blocks and the `# case` blocks of a file.
- The `.rul` and `.rl` files still in the tree (2,217 tracked) are inputs and expected outputs for the tools that read them directly: `rux/golden/vfy` (725, the verifier), `rux/golden/opt` (230, the optimizer), `rux/golden/asm` (220, the assembler), `rux/golden/reader` (160, the `.rl` reader), `rux/golden/tier2` (45), `rux/golden/issue` (82), `rux/golden/cli` (30); the programs of the converted test sets in `rux/tests/conv` (427), `rux/wasm/tests` (55) and `rux/tests/m2-vfy` (51); and 12 hand-written `.hand.rul` files in `rux/tests/rux`, among them the verifier-error programs `verr_*.hand.rul`. The `.rux` tests that replaced other `.rul` programs are in git history (commits "tests: converted ..." and "tests: delete the conv .rul programs").
- Zig: no `.zig` file is tracked. `stdlib/zig/` (49 tracked `.rux` files) keeps its name as a library. `tools/crosskernel/` (31 tracked files: Python, a few text data files and `check_lean.sh`) is the cross-checker that `rux/check_crosskernel.sh` runs; it is not part of `check_all.sh`.
