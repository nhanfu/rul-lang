# Rux and Rul

Rux is a small systems language. This repository holds its compiler, which is written in Rux and builds itself without Rust, plus the Rul binary format (`.rul` text, `.rl` binary) that the compiler uses between its stages.

The current state of the toolchain, its gates and its tests is described in **[`rux/README.md`](./rux/README.md)**. The other documents in this tree are either guides for the current language or records of earlier work (see "Documents" below).

## What the tree contains

- The compiler and its tools, in Rux (`rux/*.rux`, `rux/cli.rux` for the `rul` command). `bash rux/bootstrap.sh` builds them into `rux/build/` with no Rust installed. The bootstrap seeds are in `rux/seed/` and `rux/seed-rux/`.
- The backend that is checked end to end is the x86_64 Linux one (`rux/x64.rux`). The bootstrap also builds the other backends `a64`, `a64m` and `x64w`; this README does not check them.
- The Rust sources (`src/`, `Cargo.toml`) are not in this tree. The Rust reference compiler that the goldens in `rux/golden/` were recorded with is not here either; the goldens are frozen.
- Programs are checked by the compiler before they are built. A `.rux` program is proved, or `ruxc` refuses it. The exception is `ruxc --allow-unverified`, which builds an unproved program with a warning. Details: `rux/README.md`, "Bootstrap without Rust".

## Build and run a program

```sh
bash rux/bootstrap.sh                  # full build: three stages, stage 2 and 3 must be identical
rux/build/ruxc prog.rux prog         # compile prog.rux to ./prog (asm, vfy, x64)
./prog; echo "exit $?"
```

`bash rux/bootstrap.sh --quick` builds in one stage with the tools already in `rux/build/`. Use it for work in progress. Run the full bootstrap before a commit.

A program's `entry fn main` returns an `i64`. Without `sys_exit`, that value is written to stdout as 8 bytes, little-endian, and the exit code is 0. Example: a program whose `main` returns 42 writes `2a 00 00 00 00 00 00 00`.

**Run-time checks.** Built programs have no run-time checks: no index, region length, call depth, loop bound or function table check. A mistake the proof did not catch reads or writes the wrong memory. `x64 --checks` builds the same program with the checks on (traps 70, 71, 74, 76, 78) for comparing builds. See `rux/README.md`.

## Tests

```sh
rux/build/rul test rux/tests/rux/chan_try.rux   # the test blocks and # case blocks of one file
sh rux/check_all.sh                             # bootstrap, every rux/tests/rux file, the default gates
```

`rul test` takes a file or a folder argument; with no argument it fails with a shell syntax error. `rux/tests/rux/` holds the compiler's tests. `rux/README.md`, "Tests and gates", lists the gates that `check_all.sh` runs and the other gate scripts.

## The `rul` command

The `rul` built from `rux/cli.rux` supports these subcommands (each checked by running it): `test FILE`, `check FILE` (a `.rux` file is built with its proof), `new DIR`, `guide [topic]`, `version`, and `help`. Other subcommands print `rul-selfhost: unsupported subcommand`; `rul trace` prints that its debugging command was removed. The `rul help` text lists commands of the earlier Rust CLI and is not a list of what this tree supports.

`rux/build/ruxc` compiles a `.rux` program to an executable, as above.

## Documents

- [`rux/README.md`](./rux/README.md): the current toolchain, its bootstrap, its gates and its tests.
- [`doc/TESTS.md`](./doc/TESTS.md): the record of how the tests were converted (history; its header says where the current layout is described).
- [`doc/guide/`](./doc/guide/): short Rux guide cards (`start`, `values`, `regions`, `control`, `errors`, `proofs`, `modules`, `packages`, `test`); `rul guide <topic>` prints the same cards.
- [`rux/golden/README.md`](./rux/golden/README.md): the frozen expected outputs and how they were recorded.
- [`CONTRIBUTING.md`](./CONTRIBUTING.md): how to contribute.
- `doc/ROADMAP.md`, `doc/CHANGELOG.md`, `doc/rul_spec_v1.md`, `doc/design/`: records of the earlier Rust-era Rul product and its binary format. They are not updated to the current tree; `doc/CHANGELOG.md` is the history of changes.
- `tools/editors/README.md`: editor support for `.rux` and `.rul` files and the `ruxc` errors on save.

`sh install.sh` builds the toolchain of this checkout and puts the `rul` and `ruxc` commands in `~/.local/bin` (Linux x86_64; `RUX_HOME` and `RUL_INSTALL_DIR` change the places). Run without a checkout, it clones the `develop` branch first.

## Name and license

- License: MIT or Apache-2.0, at your option. See [`LICENSE-MIT`](./LICENSE-MIT) and [`LICENSE-APACHE`](./LICENSE-APACHE). Redistributions keep the notice in [`NOTICE`](./NOTICE).
- The name and marks: [`TRADEMARK.md`](./TRADEMARK.md).
- Citation: [`CITATION.cff`](./CITATION.cff).

Creator and lead architect: Tran Trong Tri (Tymon Tran).
