# Self-hosting

The Rul compiler is being ported to Rul one part at a time. The Rust compiler stays the
reference: each ported part must produce the same bytes as its Rust counterpart.

| Part | Rul source | Rust reference | Check |
|------|------------|----------------|-------|
| `.rl` reader | `rl_reader.rul` | `RulProgram::from_rl_bytes` in `src/bytecode.rs` | `tests/selfhost_rl_reader.rs` |
| x86_64 Linux backend | `x64.rul` | `src/aot.rs` (behaviour of the built binaries) | `selfhost/check_x64.sh` |
| `.rul` assembler | `asm.rul` (from `asm/`) | `src/transpiler.rs` (`rul build` packing) | `selfhost/check_asm.sh` |

With the assembler and the backend in Rul, `selfhost/bootstrap.sh` builds both from source with
no Rust at all (see the end of this file). The verifier is not ported yet.

## `.rl` reader

`rl_reader.rul` reads one `.rl` image on stdin, checks it in the same order as the Rust
reader, and prints either a dump of the decoded program (exit code 0) or the first error
(`ERR <Variant> [values]`, exit code 1). The dump format is described at the top of the file.

```sh
cargo run --release -- build selfhost/rl_reader.rul
./build/rl_reader < some_program.rl
cargo test --release --test selfhost_rl_reader -- --nocapture
```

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
calls; growable regions; constant data; SysRead, SysWrite, SysExit, SysArgc, SysArgv) with
the same trap exit codes as the Rust AOT backend (70 loop bound, 71 bounds, 72 division,
74 region allocation, 75 call depth or stack budget). Any other opcode stops with
`ERR unsupported opcode <op> at node <index>` and exit code 2.

```sh
target/release/rul build selfhost/x64.rul        # stage 0, built by the Rust compiler
./build/x64 < build/some_program.rl > some_program && chmod +x some_program
selfhost/check_x64.sh                            # fixpoint + behaviour checks
```

`check_x64.sh` needs only an existing `rul` binary, no Rust build. It checks that the backend
compiles its own `.rl` to a fixpoint (stage 1 and stage 2 binaries are byte-identical), then
runs every program in `selfhost/tests/x64` (with several argument lists) and the
`perf`/`bench`/`examples` corpus both ways and compares stdout, stderr and exit code.
Current result: 100 runs identical, 0 different; 31 corpus programs use opcodes not covered
yet (f64 arenas, BrTable, CallIndirect, RegionMove, files, clock, sockets, channels, tasks, FFI).
Binaries from this backend run about 2x slower than Rust AOT binaries on the reader and the
backend itself.

## `.rul` assembler

`asm.rul` reads one `.rul` source on stdin and writes the `.rl` image on stdout, byte for byte
the image that `rul build` packs (assembly only: the verifier is a separate pass, not ported
yet). Errors print `ERR line <n>: <message>` on stderr with exit code 1.

The file is generated from the parts in `asm/` by `asm/gen.sh` (it adds the keyword and opcode
tables, the function table and local initialisation; see the script). The generated file is
checked in, so building it needs neither the script nor Python.

Supported: everything the selfhost sources and most of the corpus use (const, default, local,
cap, data segments, export/import, proof, func_region_effect, node lines, `%x = ...`, call
syntax, operand classes of every opcode). Not yet: `record`, `arena`, `br_table`, `call_table`,
`chan`, `ffi`, `c_export`, raw section directives, and float constants.

```sh
selfhost/check_asm.sh selfhost/*.rul selfhost/tests/x64/*.rul   # compare with the Rust packer
```

Current result: identical `.rl` for all 18 selfhost files (the assembler included) and for all
48 corpus files that avoid the directives above; the other 37 corpus files stop with a clear
`unsupported directive` error.

## Bootstrap without Rust

`seed/asm` and `seed/x64` are x86_64 Linux binaries of the two tools, built by the tools
themselves. `bootstrap.sh` rebuilds both from their Rul sources with the seeds (stage 1), then
again with the stage 1 tools (stage 2), and checks that stage 1 and stage 2 are identical. It
also writes `build/rulc`, which compiles a program with the two tools:

```sh
selfhost/bootstrap.sh
selfhost/build/rulc program.rul program && ./program
```

The seeds are a fixpoint: the bootstrap reproduces them byte for byte. To refresh them after a
change to `asm.rul` or `x64.rul`, run the bootstrap and copy `build/asm` and `build/x64` over
`seed/`. Programs built by `rulc` are not verified yet, so only verified programs (or programs
checked with `rul check`) should be trusted until the verifier is ported.
