# Rux toolchain

The Rux compiler and its tools are written in Rux (`rux/*.rux`). `rux/bootstrap.sh` builds them into `rux/build/` without Rust: the seeds in `rux/seed/` and `rux/seed-rux/` start the build, and the stages then build each other. The intermediate form between the stages is the `.rul` text format and the `.rl` binary image.

## Tools and their roles

| Tool | Source | Role |
|------|--------|------|
| `rux` | `rux.rux` | the Rux compiler: `rux < x.rux > x.rul` |
| `asm` | `asm.rux` | `.rul` text to `.rl` image |
| `vfy` | `vfy.rux` | verifier, a filter between `asm` and `x64` |
| `x64` | `x64.rux` | x86_64 Linux backend: `.rl` to a static ELF64 (`--checks` keeps run-time checks) |
| `rul` | `cli.rux` | the `rul` command (below) |
| `ruxc` | shell script | compiles a `.rux` program: `rux`, then `asm`, `vfy`, `x64` |

`bootstrap.sh` also builds `rl_reader` (`rl_reader.rux`, reads a `.rl` image), `x64w` (Windows), `a64` and `a64m` (macOS) backends, `tier0`, `tier2`, `link`, `opt`, `hdr`, `oblig` and `diag`. The file names and their sources are in `bootstrap.sh`.

## Build

```sh
bash rux/bootstrap.sh            # three stages; stage 2 and stage 3 must be byte-identical
bash rux/bootstrap.sh --quick    # one stage with the tools already in rux/build, for work in progress
rux/build/ruxc prog.rux prog   # compile a program
./prog; echo "exit $?"
```

`bootstrap.sh` checks that stage 2 and stage 3 give the same bytes for `rux`, `asm`, `vfy`, `x64` and `hdr`. The seeds are a fixpoint: the bootstrap reproduces them byte for byte. `rux/seed/` (asm, x64) and `rux/seed-rux/rux` are refreshed only when the language changes in a way the current sources need: copy `rux/build/rux` to `rux/seed-rux/rux` after a bootstrap that passes `rux/build/rul test rux/tests/rux`.

## Run-time checks

Built programs have no run-time checks: no index, region length, call depth, call stack, loop bound or function table check, with or without a proof. A mistake that the proof did not catch reads or writes the wrong memory. `x64 --checks` keeps the checks (traps 70, 71, 74, 76, 78), for comparing builds. Still checked in every build: a failure of the system to give memory, channel errors, `data` reads, and the C-ABI arguments of a `--shared` export.

## Proofs and `ruxc`

A `.rux` program is proved or `ruxc` fails. When the obligations of the program cannot be written (a statement the proof slice does not support, for example), or for a `--shared` library, which gets no obligations, `ruxc` prints `NOT VERIFIED` and writes nothing. `--allow-unverified` builds it anyway, with a warning and without run-time checks; it does not override a refusal by the proof kernel (except in the second try below) or a byte narrowing that must be proved. A program that reads a `data` block, or that has a `loop`, `switch`, `break` or `continue`, is tried a second time with `rux --oblig-data`; a `data` read keeps its index check. A program with a `# proof_index` line gets `rux --oblig-jumps` instead: the same jumps, no `data` reads. `check_unverified.sh` and `check_jumps.sh` test this.

`ruxc` checks the modules side by side, one job per core, and reports them in the order of `rux --units`. For quick edit loops, `ruxc --dev prog.rux out` writes no obligations and does not run the proof kernel. It prints a warning that the program is not proved. Never use it for a release or a test that asks for a proof (`rux/check_dev.sh`).

`ruxc` keeps the obligations of each module of a `.rux` program in a cache, `$HOME/.cache/rux-oblig` or the directory that `RUX_OBLIG_CACHE` names; an empty `RUX_OBLIG_CACHE` turns it off. The name of an entry is the hash of the `rux` binary, the arguments, the module source and the path and content of every file the module uses. The proof kernel checks every entry again, but it does not check that an entry belongs to the source, so only the user that runs `ruxc` may write the directory. Nothing removes old entries. `check_oblig_cache.sh` tests the cache.

`check_arena.sh`, `check_arena_grow.sh` and `check_proof.sh` keep slow results in `$HOME/.cache/rux-gate`, or the directory that `RUX_GATE_CACHE` names; an empty `RUX_GATE_CACHE` turns it off. The result of the Lean theorem check is named by the hash of the Lean sources and build files; a program run (the Lean model, the library driver, each wrong library) by the hash of the program's bytes and of its input. Only passing theorem checks and runs that end with 0 or 61 without stderr are kept. `check_proof.sh` keeps each changed copy of the compiler that it builds, named by the hash of the four tools, the copy and the library files it uses. `check_run_cache.sh` tests the cache.

`ruxc --report-all prog.rux` lists every obligation the proof refuses and every one the front end did not write, on stdout, grouped by file and by kind (trap code 71, 72 or 74, `requires`, or not written); it writes no program. It checks the whole program at once, not the modules side by side, so the list is the one that decides the proof. Its exit code is 0 only when nothing is refused or unwritten. `doc/design/crash-proof-plan.md` (P4) has the count for each compiler tool.

## The `rul` command

`cli.rux` is the `rul` command written in Rux. `bootstrap.sh` compiles it to `rux/build/rul`. Each subcommand that the tree supports was run to confirm it:

- `rul test FILE_OR_FOLDER`: runs the `test "name" { .. }` blocks and the `# case` blocks of the files.
- `rul check FILE`: a `.rux` file is built with its proof and prints `ok: FILE`; a `.rul` file is verified and prints `[RUL CHECK OK]` with its cost summary.
- `rul new DIR`: creates a `.rul` project.
- `rul guide [topic]`: prints the guide cards in `doc/guide/`.
- `rul version`.

Any other subcommand prints `rul-selfhost: unsupported subcommand`; `rul trace` prints that the debugging command was removed. The text of `rul help` is from the earlier Rust CLI and lists commands this tree does not support.

`rux/build/ruxc` compiles a `.rux` program to an executable, as in "Build" above.

`rul-bench` is the same driver built with `const BENCH = 1` (`sed` turns it on, see `bootstrap.sh`). It has the commands `version`, `inspect`, `trace`, `decompile`, `verify`, `pack`, `compile` and `exec-aot`, and a default benchmark and `--fuzz`, written for the Rul toolchain: they time and fuzz the Rul tools as processes. `RUL_BENCH_QUICK=1` shrinks the benchmark. `check_bench.sh` compares it with the frozen goldens in `golden/bench` and `golden/bench/own`. The Rust oracle that recorded `golden/bench` is not in the tree, so those goldens cannot be regenerated here.

## x86_64 Linux backend

`x64.rux` reads one verified `.rl` image on stdin and writes a static ELF64 executable on stdout. It is a simple, non-optimizing code generator: every value and local lives in a stack slot. Its header comment lists the covered opcodes; any other opcode stops with `ERR unsupported opcode <op> at node <index>` and exit code 2. An image with an export table (RLFX v1) writes an ELF shared object instead (`--shared`).

The system calls other than SysExit, SysArgc and SysArgv go through small runtime routines that every executable carries: `rux/rt/sys.S` is their assembly source and `rux/rt/blob.py` turns it into the `K_RTSYS` byte string and the `RTE_*` entry offsets in `x64.rux` (the checked-in bytes are what the backend uses; GNU `as` is needed only to change the routines). They give the same results as the earlier Rust AOT runtime, error codes included: per-program virtual file descriptors (1024 entries), capability checks (`FS_READ`, `FS_WRITE`, `STDIO`, `NET`), path copy and checks, and `EINTR` retry.

```sh
sh rux/check_x64.sh          # fixpoint of the backend, then the behaviour checks
```

`check_x64.sh` checks that the backend compiles its own `.rl` to a fixpoint (stage 1 and stage 2 binaries are byte-identical), then runs the programs of `rux/tests/x64` (several argument lists each), the programs of `rux/tests/col` and the `perf`/`bench`/`examples` corpus, and compares stdout, stderr and exit code with the frozen goldens in `golden/x64`. The last run ended with `programs: 279 same, 3 guarded, 0 different, 0 unsupported`. `check_x64_checked.sh` builds the backend with `--checks` and checks that the checked build compiles the kernel and pipeline programs to the same bytes as the unchecked one.

## `.rul` assembler

`asm.rux` reads one `.rul` source on stdin and writes the `.rl` image on stdout, byte for byte the image that `rul build` packs (assembly only: the verifier is a separate pass). Errors print `ERR line <n>: <message>` on stderr with exit code 1. `asm.rux`'s header comment describes the region layout and the supported directives.

```sh
sh rux/check_asm.sh          # compares the assembler with the frozen images in golden/asm
```

## Verifier

`vfy.rux` reads one `.rl` image on stdin and checks it like `verify_program`. When the image verifies it is copied unchanged to stdout with exit code 0, so the verifier sits in a pipe between the assembler and the backend. Otherwise the first error goes to stderr in the format `verify error at node #<n>: <VerifyErrorKind as Debug>`, with exit code 1.

It covers function programs and top-level programs without arenas; i64, u8, mask and f64 scalars; locals; Block, Loop, If, Else, Br, BrIf; BrTable and CallIndirect with their proofs; Func, Call, CallArg, Return with FuncSig, region effect and proof window checks; region typestate (new, grow, load, store, free, lease, end lease, move, drop) with index proofs; constant data with segment and index proofs; link metadata (imports and exports); and SysArgc, SysArgv, SysRead, SysWrite, SysExit with their capability gates. Anything else stops with `ERR unsupported <what>` and exit code 2; a malformed image stops with exit code 3.

```sh
sh rux/check_vfy.sh          # compares verdicts with the frozen results in golden/vfy
```

## Rux sources and seeds

`rux` goes first in every stage, because each `<tool>.rux` is lowered with the `rux` of the same stage before the stage assembler sees it:

- stage 1: `rux.rux` is lowered with the seed `rux/seed-rux/rux`; the other tools with `rux.s1`; asm and x64 come from `rux/seed`;
- stage 2: the same with the stage 1 tools (every image goes through `vfy.s1`);
- stage 3: the same with the stage 2 tools.

`rux/seed/` (asm, x64) is not touched by a normal bootstrap.

## Tests and gates

- `sh rux/check_all.sh [--all] [--quick] [-j N]` runs the bootstrap (not with `SKIP_BOOTSTRAP=1`), then `rul test` on each file of `rux/tests/rux` (one job per file, `-j N` at a time), then the default gates: `check_x64`, `check_x64_checked`, `check_traps`, `check_depth`, `check_jumps`, `check_modules`, `check_lines`, `check_proof` and `tests/shared/run.sh`. `--all` runs every gate script in place of these; `--quick` runs `bootstrap.sh --quick`. `GATE_TIMEOUT` (default 900 seconds) limits one gate. The exit code is 0 when all passed.
- `rux/check_conv.py` runs the programs of `golden/conv` through `asm`, `vfy` and `x64` and compares verdict, exit code, stdout and stderr. It is not part of `check_all.sh`, and it reports differences on the programs that remain as `.rul` (its last run: 332 same, 81 different, 10 unsupported).
- `rux/tests/rux/*.rux` are the tests of the compiler: `rux/build/rul test FILE` runs the `test "name" { .. }` blocks and the `# case` blocks of a file.
- The `.rul` and `.rl` files still tracked (2,220) are inputs and expected outputs for the tools that read them directly: `rux/golden/vfy` (725, the verifier), `rux/golden/opt` (230, the optimizer), `rux/golden/asm` (220, the assembler), `rux/golden/reader` (160, the `.rl` reader), `rux/golden/issue` (82), `rux/golden/tier2` (45), `rux/golden/cli` (30); the programs of `rux/tests/conv` (430), `rux/wasm/tests` (55) and `rux/tests/m2-vfy` (51); and 12 hand-written `.hand.rul` files in `rux/tests/rux`, among them the verifier-error programs `verr_*.hand.rul`. The `.rux` tests that replaced other `.rul` programs are in git history (commits "tests: converted ..." and "tests: delete the conv .rul programs").
- Zig: no `.zig` file is tracked. `stdlib/zig/` (49 tracked `.rux` files) keeps its name as a library. `tools/crosskernel/` (31 tracked files: Python, a few text data files and `check_lean.sh`) is the cross-checker that `rux/check_crosskernel.sh` runs; it is not part of `check_all.sh`.
