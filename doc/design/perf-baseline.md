# Performance baseline of the compiler and the generated code (N3, steps A1, A5, A6)

Status: measured 2026-12-28. Steps A1, A5 and A6 of `compiler-perf-safety.md` section 3 (the N3 plan; see the note below).
**The A1 gate FAILED** (section 2.3): two back-to-back runs differ by more than 5% for most entries.

## 0. Commit and machine

| | |
|---|---|
| compiler sources | commit `206d314d` (branch `claude/n3-measure`); `rux/bootstrap.sh` built it: `asm 405372 bytes, vfy 556912 bytes, x64 364714 bytes, stage 2 == stage 3` |
| `uname -a` | `Linux arbin-nhann 7.0.0-48-generic #48-Ubuntu SMP PREEMPT_DYNAMIC Wed Dec 2 13:12:37 UTC 2026 x86_64 GNU/Linux` |
| `nproc` | 12 (shared machine: load average about 2 during the runs, from other sessions) |
| tools | `cc` 15.2.0 (`-O3 -march=native`), Python 3.14.4, `/usr/bin/time`; `perf` installed but blocked (section 4) |

The design text is `doc/design/compiler-perf-safety.md`, which is not in this branch. It was read from commit `66d23bd0` (`git show 66d23bd0:doc/design/compiler-perf-safety.md`), section 3.

## 1. How to run

```
bash rux/bootstrap.sh                                  # builds rux/build (about 2 minutes)
bash tools/perf/compile/run.sh 5 [OUT]                 # A1: each tier, 16 inputs, 5 timed runs each
python3 -I tools/perf/stats.py compare A/summary.tsv B/summary.tsv   # the run-to-run gate
bash tools/perf/codegen/run.sh 30 [OUT]                # A5: the generated-code benchmark set
bash tools/perf/compile/phases.sh 5 [OUT]              # A6: the front end split by its stop flags
python3 -I tools/perf/stats.py table OUT/summary.tsv [peak]   # the markdown tables below
```

The raw samples are in `tools/perf/results/`: `compile-gate-1`, `compile-gate-2`, `codegen-run1`, `phases-run1`
(each has `samples.tsv`, `summary.tsv`, and `modes.tsv` or `checks.txt`). Each sample is one process run:
wall time from fork to wait4, and the child's peak RSS (`tools/perf/measure.py`).

## 2. A1: wall time and peak memory of each tier

The fixed set: 5 small programs (`tools/perf/v0_5_exit/{fib,sha256,brainfuck,sieve,quicksort}.rux`), the examples
(`examples/sort/{insertion,selection,bubble,counting}.rux`, `examples/join/nested.rux`), and the compiler's own tools
(`rux/asm.rux`, `rux/vfy.rux`, `rux/x64.rux`, `rux/opt/opt.rux`, `rux/rux.rux`). `examples/employee` is left out: it is
several modules, and `rulc` checks those one unit at a time, which this driver does not do.

Each tier runs in the order `rulc` uses: `oblig` (the obligation generator, `rux --oblig`, or `--oblig-jumps` /
`--oblig-data` when `rulc` would use them), `kernel` (`rux/build/oblig` on those obligations), `rux` (front end; with
`--proved` when the kernel accepted the obligations, which `rulc` also does), `asm`, `vfy`, `opt`, `x64`. Each tier has one
untimed warm-up run and 5 timed runs. Times are medians, in milliseconds. `-` means the tier was not run, because the
program was refused before it or the kernel does not run on a refused obligation set.

### 2.1 Median wall time (ms), run 1 (`tools/perf/results/compile-gate-1/summary.tsv`)

| case | oblig | kernel | rux | asm | vfy | opt | x64 |
|---|---|---|---|---|---|---|---|
| small/fib | 2.46 | 1.14 | 1.74 | 2.82 | 1.12 | 34.59 | 1.16 |
| small/sha256 | 34.06 | 10.06 | 8.40 | 7.55 | 2.05 | 34.81 | 2.30 |
| small/brainfuck | 10.88 | 2.79 | 6.57 | 5.35 | 1.54 | 50.43 | 2.32 |
| small/sieve | 6.93 | 2.20 | 3.52 | 5.58 | 2.09 | 57.31 | 2.24 |
| small/quicksort | 14.48 | 3.62 | 4.15 | 5.79 | 1.88 | 54.34 | 1.55 |
| examples/sort-insertion | 10.19 | 3.69 | 2.46 | 4.11 | 1.81 | 69.45 | 2.12 |
| examples/sort-selection | 19.02 | 6.33 | 3.55 | 4.57 | 1.83 | 60.61 | 2.26 |
| examples/sort-bubble | 14.19 | 5.38 | 3.51 | 4.71 | 1.62 | 43.17 | 1.74 |
| examples/sort-counting | 9.82 | 3.84 | 3.01 | 4.21 | 1.57 | 49.62 | 2.02 |
| examples/join-nested | 8.44 | 3.37 | 3.42 | 4.54 | 1.68 | 45.56 | 1.96 |
| tools/asm | 833.32 | 63.29 | 379.42 | 70.44 | 22.31 | 66.95 | 27.32 |
| tools/vfy | 1875.70 | 122.86 | 984.34 | 129.17 | 24.36 | 57.00 | 46.27 |
| tools/x64 | 581.79 | - | 271.31 | 47.43 | 17.34 | 63.05 | 17.36 |
| tools/opt | 242.67 | 6.53 | 101.77 | 28.02 | 9.12 | 43.90 | 6.81 |
| tools/rux | 21456.88 | - | 12701.59 | 373.59 | 142.27 | 180.65 | 416.90 |

Peak RSS (MiB, `tools/perf/results/compile-gate-1/summary.tsv`, column `peak_rss_kib`): about 6 for the small programs and
the examples; 8 to 31 for the obligation runs of the tools (`tools/rux`: 70); 36 for the front end on `rux/rux.rux`.
`opt` peaks at 100 to 104 MiB on every input, so its time (34 to 100 ms here) is mostly the setup of that reservation.

Why the tiers refuse, from the stderr of the runs:
- `tools/rux` obligations: `rux/rux.rux:22:1: the proof slice ran out of space` (the known kernel capacity limit, N3 step B4).
- `tools/x64` obligations: `rux/x64.rux:30:1: the proof slice does not support this expression 'cap'`.
- `tools/vfy` obligations: `this 'grow' may take the arena past its max` at `vf/out.rux:151` (N3 step B1).
- The small programs are not proved (`kernel` exits 1): e.g. `fib.rux:13:24` index may be out of range; `rux` then runs without `--proved`.
- Proved: the four sort programs (`insertion` through the data mode, the others through the normal mode) and `join/nested`.

### 2.2 Gate of A1: two runs in a row

`tools/perf/results/compile-gate-1` and `compile-gate-2` were run back to back, with the same command
(`run.sh 5`). `python3 -I tools/perf/stats.py compare` gives:

```
pairs compared: 103; within 5%: 8; above: 95
sum of medians: 42.21 s vs 37.04 s, relative difference 12.26%
```

The gate says: a run-to-run difference under 5%. It FAILED. The large entries vary the most, and they are the ones that
matter: `tools/vfy` obligations 1.88 s vs 1.37 s (27%), `tools/asm` obligations 0.83 s vs 0.62 s (26%), `tools/vfy`
front end 0.98 s vs 0.73 s (26%), `tools/rux` obligations 21.5 s vs 18.6 s (13%), `tools/rux` front end 12.7 s vs 11.6 s (9%).
The short entries (under 10 ms, where process start-up dominates) are the worst in relative terms.

What it means: on this shared 12-core machine, the run-to-run difference is 9 to 27% for entries above 0.1 s, and
more for short runs. The 5% bar is not met by this method (5 runs, medians, no pinning, other sessions
running). I did not tune the method to pass. Things that would be tried next, not done here: pin each run to one core
(`taskset`), take the minimum rather than the median, and run on an idle machine (the design's D-C4 asks for the
developer's own Linux machine for published numbers).

### 2.3 Failures and gaps in A1

- The gate (section 2.2).
- `examples/employee` is not in the set (multi-module; see above).
- Tools whose obligations refuse have no kernel time (`-`), and their front end is timed without `--proved`.

## 3. A5: the generated-code benchmark set

Each case is one whole process (wall time from fork to exit, including loading the input), 30 runs for the f64 column,
10 for sha256 and asm, 200 for the sort and join programs. Median and p95 are taken from the raw samples (nearest rank for
p95). Command: `bash tools/perf/codegen/run.sh 30 [OUT]`. Raw samples: `tools/perf/results/codegen-run1/samples.tsv`.

| case | implementation | n | median | p95 | peak RSS (MiB) |
|---|---|---|---|---|---|
| f64-column (64 MiB, select and sum) | Rul AOT (`tools/perf/c-vs-rul/main.rux`) | 30 | 8.42 ms | 11.64 ms | 64.0 |
| f64-column | C, AVX2 intrinsics, `-O3 -march=native` (`main.c`) | 30 | 47.39 ms | 52.20 ms | 65.8 |
| f64-column | C, `-O3 -march=native -ffast-math`, auto-vectorized | 30 | 34.96 ms | 44.64 ms | 65.8 |
| hash-sha256 (64 MiB message) | Rul AOT (`tools/perf/v0_5_exit/sha256.rux`, built `--allow-unverified`) | 10 | 6360 ms | 7745 ms | 64.0 |
| sort-insertion (8 values) | Rul AOT | 200 | 0.998 ms | 1.215 ms | 6.0 |
| sort-selection | Rul AOT | 200 | 1.091 ms | 1.405 ms | 6.0 |
| sort-bubble | Rul AOT | 200 | 1.115 ms | 1.411 ms | 6.1 |
| sort-counting | Rul AOT | 200 | 1.059 ms | 1.410 ms | 6.0 |
| join-nested (2 arrays of 8) | Rul AOT | 200 | 1.152 ms | 1.441 ms | 6.0 |
| compiler-asm (`asm` on `rux/rux.rux`'s output, 2.3 MB) | `rux/build/asm` | 10 | 307.3 ms | 340.1 ms | 16.6 |

Checks before timing (`tools/perf/results/codegen-run1/checks.txt`): the Rul f64 result equals the C result
(`6.9236808061e+11`), and the Rul sha256 digest equals `sha256sum` of the same 64 MiB message. All nine executables built.

Reading these numbers:
- The f64 C numbers moved between two runs in this session (33.7 ms to 47.4 ms median for the intrinsics build), so the
  ratio of about 5.6x is not stable. Both sides read the 64 MiB file, so the difference includes the loader, not only the kernel.
- The sha256 program was refused by the proof kernel (`index 'base' may be out of range for 'sha256.state'`, `sha256.rux:68:26`).
  It was built with `--allow-unverified`, so its run-time checks are in: the 6.4 s is not the speed of a proved program.
- `join-nested` returns its pair count (5) as the exit code, so its `nonzero_exit` column is 200 of 200 by design.

**Reference programs missing:** hash-sha256 (no C or Zig version in the repository; `tools/bench/rul50/ref/RUL50-48.rux`
calls libcrypto's SHA256); the four sort programs and `join/nested` (no C or Zig version); compiler-asm (no reference). The rul-bench
driver (`rux/cl/bench.rux`) has ten f64 pipelines (`K_BS_P01` to `K_BS_P10`) as embedded `.rl` text; they are not in this
set. rul-bench has no hash kernel. The `rux-zig-oracle` branch has a Zig oracle of the front end (lex, parse, lower), not a benchmark, so it gives no reference.

## 4. A6: where the front end spends its 10 seconds

Target: `rux/rux.rux` (11 KB of source, 2.35 MB of `.rul` text). Command: `bash tools/perf/compile/phases.sh 5 [OUT]`.
Raw samples: `tools/perf/results/phases-run1/`.

**No function-level profile.** The step asks for the 10 most expensive functions from a sampling profiler. None works here:
- `perf` is installed (`/usr/bin/perf`) but cannot open any events: `perf record` fails with "Failure to open any events for recording" because `/proc/sys/kernel/perf_event_paranoid` is 4.
- `valgrind` is not installed.
- The Rux binaries have no symbols (`nm rux/build/rux`: "no symbols"), so a profile would show addresses even if it ran.
- The compiler writes no timing output of its own.

So the fallback is per-phase timing from the compiler's own stop flags (`--tokens`, `--ast`, `--check`, `--no-check`):

| stop flag | what runs | median wall | p95 | phase time (difference of medians) |
|---|---|---|---|---|
| `--tokens` | lexer | 1.8 ms | 2.0 ms | lex: 0.002 s |
| `--ast` | lexer, parser | 286.9 ms | 365.1 ms | parse: 0.285 s (2.8%) |
| `--check` | everything, prints nothing | 10327 ms | 10518 ms | after parse: 10.04 s (97%) |
| `--no-check` | everything without the check | 10438 ms | 11203 ms | |
| (default) | everything, prints the `.rul` | 10142 ms | 10329 ms | output: inside noise |

The flags cannot separate the work after the parser. `--check` and `--no-check` cost the same, so the check itself is not
where the time goes, and emitting the text is inside the noise. The 97% lies in the lowering and analysis that every
mode after `--ast` runs. Naming its functions needs a function-level profile, which this machine cannot give.

Two ways to get that profile, neither done here:
- The ptrace sampler described in the team's notes (`rux-generator-speed`): it walks the frame chain of a traced child and
  names functions by their prologue bytes. It works here (`ptrace_scope` is 1), and it was used for the obligation generator.
  Its function names come from the lowered `.rul` text, so it needs a map from code addresses to functions; that map is
  the job of N3 step A2.
- A permission change for `perf` (`perf_event_paranoid` of 1 or less, or `CAP_PERFMON`) on the developer's machine; that is a system setting, which I did not change.

The number differs from the design's 24.6 s (`2b9af35`, 4 CPUs, another container). Same program, another commit and
machine: do not compare the two directly.

## 5. What is not done

- A1 gate: failed (section 2.2).
- A6: no 10-function table (section 4).
- A5: the four reference-less cases and the sha256 unproved build are stated in section 3.

The design text (`compiler-perf-safety.md`) is not in this branch; it is read from `66d23bd0`.
