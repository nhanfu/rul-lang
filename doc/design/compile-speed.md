# Making the Rux compiler compile faster

Measured 2026-12-30 on branch `claude/rux-compile-perf` (12-core x86_64, shared machine). The older figures in
`compiler-perf-safety.md` and on `claude/n3-measure` (12.7 s front end) no longer hold.

## What a user waits for

The whole `rux/build/ruxc prog.rux out` run, proof cache off:

| program | time |
|---|---|
| small (`examples/sort/bubble.rux`) | 0.05 s |
| medium (`examples/ftlc/lexer/lexer.rux`, 1,300 lines) | 0.12 s |
| large (`rux/vfy.rux`, `rux/x64.rux`, several modules) | 0.9 s, 1.8 s |
| the compiler itself (`rux/rux.rux`, 47 modules; ends NOT VERIFIED) | 32 s |

Small and medium programs have nothing worth changing. The time is in programs with many modules.

Where the 32 s go (stages of `ruxc`, from a process trace):

| stage | time | how it runs |
|---|---|---|
| obligations and kernel, module by module | 13 s | side by side, in fixed batches; a batch waits for its slowest module |
| modules without obligations, type check only | 11 s | one after another |
| obligations of the whole program (runs out of space) | 4.5 s | alone, at the end |
| front end | 2.7 s | alone |
| assembler and verifier | 0.1 s | |

## Inside the compiler

`perf` is not allowed on this machine. A ptrace sampler was used (1 ms), with a function map printed by a scratch
copy of `x64` that reproduces `rux/build/rux` byte for byte.

| run | hot spots (share of own time) |
|---|---|
| front end on `rux.rux`, 2.5 s | `fn_dense` 53%, `tkeqt` 25%, `find_fn` 9% |
| `--oblig-data` on `rux.rux`, 4 s | `tkeqt` 39%, `fn_dense` 34%, `find_fn` 17% |
| `--module --oblig` on `rx/ob7.rux`, 1.6 s | `tkeqt` 60%, `find_fn` 29% |
| `--module` on `rx/ob8.rux`, 0.7 s | `tkeqt` 53%, `find_fn` 23%, `emit_prelude` 10% |

Nearly all of it is scanning a list again and again:

- `fn_dense` counts all functions before a given one, and the function table writer asks once per function.
- `find_fn` compares a name with every function. `tkeqt` is that comparison. The two main users look up every
  call token and every call node of the program. A hash table of function names already exists.
- `emit_prelude` looks back over all earlier tokens to see whether a built-in constant was already written.

## What FTLC does, and what applies

| FTLC | here |
|---|---|
| names are found through hash tables (`support/hash.h`, `StringHash`) | applies: use the existing table at the hot call sites |
| work is handed to a pool of threads, biggest first (`support/parallel.h`) | applies to `ruxc`: run module checks in a job pool, biggest file first |
| results are cached by the content that produced them (`driver/cache.cpp`) | already done for accepted obligations. Failures are not cached, on purpose; left as is |
| threads inside one compile (per function) | does not apply: the Rux compiler is one thread, and the backend takes 0.1 s |
| compact data layout | does not apply: the compiler already uses flat arrays |

## Changes, in the order they are made

| change | expected gain | output |
|---|---|---|
| function table writer keeps a running count instead of calling `fn_dense` | front end of `rux.rux` about 2.7 s to 1.5 s | identical |
| hot `find_fn` call sites use the hash table | module runs 50 to 80% faster | identical |
| `ruxc`: check the modules without obligations inside the side-by-side jobs | up to 10 s of 32 s | identical, errors still in module order |
| `ruxc`: whole-program obligations start while the modules are still being checked | up to 4 s of 32 s | identical |
| `ruxc`: job pool instead of batches, biggest module first | a few seconds on `rux.rux` | identical |
| built-in constants: remember which were written | about 10% of a module run | identical |

A change that shows no gain is dropped.

## How it is checked

- Every `.rux` file of the repository, frozen before the first change, goes through the front end in six modes
  (plain, `--mark-narrowing`, `--oblig`, `--oblig-data`, `--module`, `--module --oblig`). Exit code, output and
  error text must not change.
- `ruxc` binaries and messages for a set of programs must not change.
- `bash rux/bootstrap.sh` (stage 2 equals stage 3), `rul test rux/tests`, `check_proof`, `check_docs`.
- Times are alternating runs of the old and new tools on the same frozen sources; the range is reported because
  other work runs on the machine.

No proof rule changes, and no check is made weaker.

## Result

Old tools (the branch before this plan) and new tools compiling the same frozen sources, alternating, 5 runs each,
load average 2 to 4, proof cache off. Medians.

| whole `ruxc` run | before | after |
|---|---|---|
| `rux/rux.rux` (ends NOT VERIFIED, as before) | 31.3 s | 2.33 s |
| `rux/x64.rux` (ends NOT VERIFIED, as before) | 1.78 s | 0.47 s |
| `rux/cli.rux` (ends NOT VERIFIED, as before) | 1.80 s | 0.45 s |
| `rux/vfy.rux` | 0.89 s | 0.43 s |
| `examples/ftlc/lexer/lexer.rux` | 0.10 s | 0.09 s |
| `examples/sort/bubble.rux` | 0.04 s | 0.04 s |

| one compiler process | before | after |
|---|---|---|
| front end on `rux.rux` | 2.66 s | 0.31 s |
| `--oblig-data` on `rux.rux` | 4.11 s | 0.38 s |
| `rx/ob7.rux --module --oblig` | 1.55 s | 0.11 s |
| `rx/ob8.rux --module` | 0.66 s | 0.11 s |

With a filled cache (the default for a user, 3 runs): `rux.rux` 31.5 s to 2.74 s, `vfy.rux` 0.65 s to 0.40 s.

Where the plan was wrong:

- The slow part of `emit_prelude` was not the look back over earlier tokens. It was trying every built-in name for
  every identifier. A "seen" table was written, showed no gain and was dropped; a test of the first byte replaced it.
- Starting the whole-program obligations early was not done: after the lookup changes that pass takes 0.4 s, and only
  a program too big for the kernel reaches it with time to save.

Left over:

- On `rux.rux` the filled cache is slower than no cache (2.74 s against 2.33 s). Most of its modules have no
  obligations, failures are not cached, and the cache key costs one more parse of each module.
- The largest costs that remain inside one run are names still compared one by one (region names, `find_fn` while
  parsing), `rp_copy` and `linear::writes_of`, each a small share.
