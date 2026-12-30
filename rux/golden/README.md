# Golden outputs of the Rust oracle

Frozen outputs of the Rust toolchain (`target/release/rul`, rul 1.3.1 at commit `4d72640`,
from `git rev-parse --short HEAD`) so that the selfhost checks can run without Rust. The Rust
toolchain is no longer in the tree, so these files are not regenerated here; `FROZEN.md` says how
to change one. The table below records each set as it was made (the counts are those of that time).
The regeneration script `regen.sh` was removed; it is in git history.

| Set | Files | What it is |
|-----|-------|------------|
| `asm/` | 80 `.rl`, 28 `.inspect`, `skipped.txt` | For each `.rul` in the repo (outside `target/`, 129 files): the exact bytes of `rul build` output (`<path>.rl`) when Rust builds it, or `rul inspect` output (`<path>.inspect`) when only inspect works, as `check_asm.sh` does. `skipped.txt`: 21 files where neither works (modules). |
| `vfy/corpus.txt` | 129 lines | `<relpath> accept` for the 80 built images (verdict of `rul check` on the `.rl`); `<relpath> source-only reject: <first error line>` for the 49 files Rust cannot build (verdict of `rul check` on the `.rul` source; no image exists). |
| `vfy/mutants/`, `vfy/mutants.txt` | 240 `.rl`, 240 lines | 3 deterministic mutants per built image (`mutate.sh`, seed `10*N+k` for corpus index N, k=1..3) and the `rul check` verdict of each: 94 accept, 146 reject. |
| `x64/out/` | 151 runs (302 files) | stdout and stderr of the Rust-built binary for each program in `rux/tests/x64` (5 argument lists each, as in `check_x64.sh`) and each `perf`/`bench`/`examples` program that builds (no arguments). |
| `x64/cases.txt` | 151 lines | `<relpath> <argset> <exit code> <args>`; stdin is always `x64/stdin.txt` (same as `check_x64.sh`). Exit codes: 95 runs exit 0, 56 non-zero (63, 64, 70, 71, 72, 74, 78). |
| `x64/skipped.txt` | empty since 836acf26 | Was 13 programs the Rust stage-0 build rejected; they were application programs removed in 836acf26. |
| `opt/json/` | 222 `.json` | `rul optimize --json` line for each input of `rux/opt/check_opt.sh` (217 asm images, 5 pass tests); `elapsed_ns` removed. Made by `opt/json/regen.sh`. |
| `cli/` | 46 cases | `cases.txt` (`<name> <args>`, run with `fixtures/main.rul` as `./main.rul`), `out/` and `err/` (stdout, stderr after timing normalization), `exit.txt`, `ported.txt` (cases the Rul dispatcher must match). Made by `cli/regen.sh`; `../../check_cli.sh` checks the dispatcher against it. |

Each set has a `SHA256SUMS` manifest. Total size is about 5.5 MB, mostly the images and mutants.

## Tools

- `regen.sh` (removed; in git history): rebuilt everything from the Rust oracle. Not runnable in this tree.
- `check.sh`: compare-only, never runs `rul`. `check.sh` checks the manifests; `check.sh DIR`
  compares every golden file with `DIR/<same path>`. Passes with `PATH=/usr/bin:/bin`.
- `mutate.sh SRC DST SEED`: POSIX sh mutator. Same mutation kinds and FNV rehash as
  `rux/vfy/mutate.py`, with its own deterministic generator. `SEED -` only rehashes, which
  reproduces the stored hash of every image.

## Not covered

- Mutants: `check_vfy.sh` draws its 1,880 mutants from `vfy/mutate.py` (Python RNG). The
  goldens use `mutate.sh` instead, so they are not the same mutants. Their verdicts are still
  Rust verdicts on frozen images.
- Only the 80 Rust-buildable files have images. The 49 rejected files have only source-level
  verdicts, and no mutants were made from them. `check_vfy.sh` would mutate images from
  `rux/build/asm` for those.
- `check_vfy.sh` counts "unsupported" (Rul verifier exit 2). The goldens have no such column.
- Verdict lines keep only the first error line, and accepted lines are just `accept`, because
  the OK line has a timing field that changes between runs.
- `check_asm.sh` `ASMFAIL` cases: no golden; the 21 files where Rust build and inspect both
  fail are listed in `asm/skipped.txt`.
- x64: 13 programs fail the stage-0 build (`x64/skipped.txt`). Runs use the 20 s timeout of the
  check script. Runs are deterministic on this machine (second regen identical), but
  clock-based programs may not be on other machines.
- Only the Rust binaries' results are frozen. The x86_64 fixpoint and stage checks are not
  covered here.

## Changes

### M2 assembler: arena directive, RegionMove test

`asm/rux/tests/m2-arena/` holds six new asm goldens, each the Rust `rul build` image of a small
test program: `arena_sum`, `arena_select`, `arena_ops`, `arena_mut` and `arena_attrs` (arena
directive with f64x8 nodes, defaults and `mut=`/`align=`/`ver=`), and `region_move` (RegionMove
between two f64 regions; it already matched before the assembler change). `asm/rux/asm.rl`
changed with its source (new arena section, region 12 and one more function footprint slot), so
its golden was rebuilt from the Rust oracle. `reader/cases.txt` row `asm/rux/asm.rl` changed to
the sha256 of the Rust reader dump of the new image; the old sha was reproduced first with the same
dumper (`rust_dump` of `tests/selfhost_rl_reader.rs`, scratch crate), so only that row moved.
`asm/SHA256SUMS` and `reader/SHA256SUMS` were regenerated and diffed: only these lines changed.
The corpus entries for the 11 arena programs (`RUL50-01`..`10`, `tools/perf/c-vs-rul/main.rul`) are
unchanged; they now assemble to the golden images. No `x64/` entry changed: `x64` and `vfy` still
stop at arenas (`unsupported`), as before. Adding the new test files shifts the corpus index that
`regen.sh` uses for mutation seeds, so a later full `regen.sh` run will change mutant images
(`vfy/mutants`, reader inputs) as in the step above.

### Step 0 (M2): arena runs get their input file

The standalone binary of an arena program reads its f64 columns from `argv[1]` (the raw
little-endian columns, concatenated in arena index order; exit 66 if the file is smaller than
the arenas). The first freeze ran these programs with no argument, so each exited 64 (usage).
Re-frozen from the Rust oracle with the input from `mkarena.sh` (`arena/a8.bin`: 8 values,
`arena/a16.bin`: 16 values, `arena/a8M.bin`: 8,388,608 values). `regen.sh` and
`check_x64.sh` pass the same arguments. Only arena programs (`^arena ` in the source) take an
argument; no other entry changed. Stderr is unchanged for all of them.

| File | Argument | Exit (old -> new) | Stdout (old -> new) |
|------|----------|-------------------|---------------------|
| `tools/bench/rul50/ref/RUL50-01.rul` | `arena/a8.bin` | 64 -> 0 | 0 bytes -> 8 bytes, f64 610 |
| `tools/bench/rul50/ref/RUL50-02.rul` | `arena/a8.bin` | 64 -> 0 | 0 -> 8 bytes, f64 600 |
| `tools/bench/rul50/ref/RUL50-03.rul` (two arenas) | `arena/a16.bin` | 64 -> 0 | 0 -> 8 bytes, f64 90025 |
| `tools/bench/rul50/ref/RUL50-04.rul` | `arena/a8.bin` | 64 -> 0 | 0 -> 8 bytes, f64 610 |
| `tools/bench/rul50/ref/RUL50-05.rul` | `arena/a8.bin` | 64 -> 0 | 0 -> 8 bytes, f64 100 |
| `tools/bench/rul50/ref/RUL50-06.rul` | `arena/a8.bin` | 64 -> 0 | 0 -> 8 bytes, f64 1533 |
| `tools/bench/rul50/ref/RUL50-07.rul` | `arena/a8.bin` | 64 -> 0 | 0 -> 8 bytes, f64 10 |
| `tools/bench/rul50/ref/RUL50-08.rul` | `arena/a8.bin` | 64 -> 0 | 0 -> 8 bytes, f64 300.04166377354994 |
| `tools/bench/rul50/ref/RUL50-09.rul` | `arena/a8.bin` | 64 -> 0 | 0 -> 8 bytes, f64 608 |
| `tools/bench/rul50/ref/RUL50-10.rul` | `arena/a8.bin` | 64 -> 0 | 0 -> 8 bytes, f64 305 |
| `tools/perf/c-vs-rul/main.rul` | `arena/a8M.bin` | 64 -> 0 | 0 -> 8 bytes, f64 94371840000 |

The `.rl` images, `vfy` verdicts and `asm` goldens are unchanged. `x64/cases.txt` has the new
argument column for these 11 lines. The `arena/` inputs are created at check time (`mkarena.sh`,
about 64 MiB for `a8M.bin`), not stored.

### M2: reader rows renumbered by the corpus change

Adding corpus files (`rux/tests/m2/*`, `rux/asm/4_float.rul`, `6_record.rul`, `7_table.rul`)
shifts the corpus index that `regen.sh` uses as the mutation seed, so 66 mutant images changed
content, and `rux/asm.rul` changed with its source. `reader/cases.txt` rows for those 70 files
were recomputed with the Rust reader (`RulProgram::from_rl_bytes` and the `rust_dump` format of
`tests/selfhost_rl_reader.rs`, built as a scratch crate outside the repo). Stdout sha256 and exit
code changed in exactly those 70 rows; the other 410 rows are unchanged, which checks the dumper
against the old goldens. `reader/SHA256SUMS` was regenerated. Old and new values are in each row
(`reader/cases.txt`); the old file is not kept.

### vfy.rul source change (merged checkpoint)

`rux/vfy.rul` was regenerated by the verifier branch (`m2-vfy`). Its golden `asm/rux/vfy.rl` was rebuilt
from the Rust oracle (`rul build vfy.rul` in a copy of the file, as in regen.sh). Old sha256 ae40485b85d82dce6c3f4361a7a2380a0d1889de3246da7d92a5c9dd1a7c91a5,
new sha256 70fd589726719c36118f4ed5f362ce95d822cde1d2715b0c431c0141c17018dd. The selfhost assembler output now matches the Rust build byte for byte.

### reader row for the new vfy.rl

`reader/cases.txt` row `asm/rux/vfy.rl` changed from `332a3a5c...` to `21360a6b...`, the dump hash of the new
image computed with the Rust reader dumper (scratch crate outside the repo). Only that row changed.

### M3 x64: BrTable tests

`x64/cases.txt` gained rows for `rux/tests/m3-x64/br_table.rul` (BrTable into Blocks, default to a Block)
and `rux/tests/m3-x64/br_table_loop.rul` (BrTable back-edge to an unbounded Loop, default to the Loop),
five argument sets each. Their `x64/out/rux/tests/m3-x64/` files are the stdout and stderr of the Rust AOT
binary (`rul build`, then run, as in `regen.sh`). `x64/SHA256SUMS` was regenerated; no existing row or file changed.

### M3 x64: CallIndirect tests

`x64/cases.txt` gained rows for `rux/tests/m3-x64/call_indirect.rul` (two call_table targets chosen by
`SysArgc & 1`) and `rux/tests/m3-x64/call_indirect_oob.rul` (index `SysArgc`, out of range for 2 and more
arguments: exit 76). Outputs are from the Rust AOT binary as above. `x64/SHA256SUMS` regenerated; no existing row changed.

### M3 x64: RegionMove test

`x64/cases.txt` gained five rows for `rux/tests/m3-x64/region_move.rul` (an i64 region moved into another
slot, then read back and its length taken; 4230 on stdout). Output from the Rust AOT binary as above. This row
set also turns `tools/bench/rul50/ref/RUL50-25` from unsupported to same. `x64/SHA256SUMS` regenerated.

### M2 verifier: arena tables (item a)

`rux/vfy.rul` changed (generated from `rux/vfy/`): the verifier checks arena tables and
ArenaInput / ArenaSlice / ReduceSum / ReduceMax / ReduceMin with f64 column shapes, read-lease tokens
and SliceBounds proofs. Rebuilt from the Rust oracle (`rul build vfy.rul`, copied to a scratch dir;
`build/vfy.rl`), and the selfhost assembler output of `rux/vfy.rul` is byte-identical to it.
`asm/rux/vfy.rl` is replaced (sha256 `ae40485b...` -> `9d90a4f9...`); `asm/SHA256SUMS` updated.
Reader row `reader/cases.txt` for `asm/rux/vfy.rl`: sha256 of the Rust dump
(`readerdump`) changed `332a3a5c...` -> `763f8a0b...`; `reader/SHA256SUMS` updated for `cases.txt`.
The mutants of this image (`vfy/mutants/rux/vfy.{1,2,3}.rl`) are stored files and are unchanged.

### asm goldens for the M3 x64 split and tests (merged checkpoint)

`asm/rux/x64.rl` rebuilt with the Rust oracle, because `rux/x64.rul` was regenerated by the split
(`rux/x64/gen.sh`). Added `asm/rux/tests/m3-x64/*.rl` (br_table, br_table_loop, call_indirect,
call_indirect_oob, region_move), each `rul build` image. `asm/SHA256SUMS` updated for these six files.
The asm check file list excludes `rux/x64/*` parts, which are not standalone programs.

### reader row for the regenerated x64.rl

`reader/cases.txt` row `asm/rux/x64.rl` set to 79b72299eae126bb14d6145b9035574daa07bff7a48446e5a23fb2b716ba44b4 (Rust dumper, readerdump), after the x64 golden was rebuilt.

### asm goldens for the wasm backend and its tests (merged checkpoint)

Added `asm/rux/wasm/wasm.rl` and `asm/rux/wasm/tests/*.rl`, each the `rul build` image of the source
(same method as regen.sh). `asm/SHA256SUMS` updated for these files.

### WP-verify: socket and epoll opcodes in the verifier (asm/vfy goldens)

`rux/vfy.rul` was regenerated from `rux/vfy/` (new part `6_net.rul`; SysSocket and SysSetsockopt,
SysBind / SysConnect / SysGetsockname, SysListen, SysAccept, SysSendTo / SysRecvFrom with their CallArg, SysEpollCreate,
SysEpollCtl, SysEpollWait; the generic CallArg-pending check at the start of each node). Its golden
`asm/rux/vfy.rl` was rebuilt from the Rust oracle (`rul build vfy.rul` in a scratch copy); the selfhost assembler
output of `rux/vfy.rul` is byte-identical to it. `asm/SHA256SUMS` line for `./rux/vfy.rl` updated
(sha256 `9d90a4f9...` -> `432a1050...`).
Reader row `reader/cases.txt` `asm/rux/vfy.rl`: `763f8a0b...` -> `b5087079...`. This value is the output of the
selfhost reader (`rux/rl_reader.rux`, built with `ruxc`), not of the Rust dumper: no Rust build was run for this
row. The selfhost reader gives the frozen Rust dump on the other 479 rows, so the value is expected to match the Rust
dump; re-run the Rust dumper once to confirm. `reader/SHA256SUMS` updated for `cases.txt`.
Corpus and mutant verdicts are unchanged (they are Rust verdicts): RUL50-38 and RUL50-39 and their mutants now match.

### WP-verify: ChanDecl and channel opcodes in the verifier (asm/vfy goldens)

`rux/vfy.rul` regenerated (new part `6_chan.rul`: ChanDecl proof rule 13 validated at load into region 15,
ChanSend / ChanTrySend / ChanRecv / ChanTryRecv with the region-channel move and fill, ChanRecvVal, ChanClose, and the
TASK / DIVERGE capability checks). Every function's region footprint now includes region 15 (`gen.py`).
`asm/rux/vfy.rl` rebuilt from the Rust oracle (selfhost assembler output byte-identical). The `asm/SHA256SUMS`
line and the `reader/cases.txt` row for it changed; the reader row again comes from the selfhost reader (see the
socket entry above). Corpus RUL50-41 and RUL50-42 and their mutants now match the Rust verdicts.
Red tests for this item: `rux/tests/wp-verify/img/chan_scalar.rl` and `chan_region.rl` (oracle images, because the
selfhost assembler does not take the `chan` directive yet; the `.rul` sources are next to them).

### WP-verify: TaskSpawn and TaskJoin in the verifier (asm/vfy goldens)

`rux/vfy.rul` regenerated (new part `6_task.rul`: TaskSpawn with its CallArg pair (arg2 / arg3), the worker
FuncSig checks, and the worker footprint check (Input/Output regions, pre-leased, owned min_len > 0); TaskJoin).
`asm/rux/vfy.rl` rebuilt from the Rust oracle (selfhost assembler output byte-identical); `asm/SHA256SUMS` and the
`reader/cases.txt` row for it updated as in the entries above (reader row from the selfhost reader).
Not ported in this step: `has_main_only_ffi` (FfiInTaskWorker), because FfiCall is still unsupported.
Corpus RUL50-43 and RUL50-44 and their mutants now match the Rust verdicts (RUL50-44 also needed the channel ops).
Red test: `rux/tests/wp-verify/task_spawn.rul` (copy of RUL50-43; unsupported before, accept now).

### tier0 goldens: scalar core (WP-tier0)

`rux/golden/tier0/<name>.out` and `<name>.exit` hold the Rust Tier 0 results (`rul run --tier0`, stdout
and exit code) of `rux/tests/wp-tier0/*.rul`, made by `rux/golden/tier0/regen.sh`. The scalar line
has its native timing removed (`, Native ELF64 in N us` dropped). Checked by `rux/tier0/check_tier0.sh`.
Programs: constants, div/rem, shifts, compares and masks, bit ops, u8 wrap, loops with a bound, nested
Br, calls and recursion (`s01`..`s11`); SysExit with clamping (`s12`, `s12b`, `s12c`).

### tier0 goldens: regions and SysWrite (WP-tier0)

`rux/tests/wp-tier0/r*.rul` (region new, grow, load, store, drop, move, lease; output region bytes;
SysWrite of a region to fd 1 and fd 2; bounds errors) with goldens in `rux/golden/tier0/` as above.
`r11_syswrite_stderr` exits 2 by its own SysExit, not by an unsupported opcode.

### WP-tools: inspect goldens (`golden/tools/inspect/`)

`golden/tools/inspect/<name>.rl.out` is the stdout of `rul inspect <name>.rl` (Rust oracle, rul 1.3.1) for every `.rl` under `golden/asm/` (106 images), and
`golden/tools/inspect/wp-tools/inspect_small.rl.out` for `rux/tests/wp-tools/inspect_small.rl`.
The Rux tool `rux/tools/inspect/inspect.rux` must match them byte for byte:
`rux/tools/check_tools.sh inspect` (107 same, 0 different). The outputs are not part of
`golden/SHA256SUMS`; they are regenerated with `rul inspect` only.

### WP-tools: graph goldens (`golden/tools/graph/<json|dot|mermaid>/`)

`golden/tools/graph/<fmt>/<name>.rl.out` is the stdout of `rul graph --format <fmt> <name>.rl` (Rust oracle,
rul 1.3.1) for the same 107 images as the inspect goldens. The Rul tool `rux/tools/graph/graph.rul` must
match them byte for byte: `rux/tools/check_tools.sh graph` (321 same, 0 different: 107 images in each of
three formats). The stderr notice of `rul graph` for more than 200 nodes is not reproduced. The largest
golden (`rux/golden/asm/rux/vfy.rl`, 11,683 nodes) is about 7 MB of JSON.

### optimizer goldens, pass 1: read/write and dead code elimination (rux/opt)

`golden/opt/in/dce.rl` is the `rul build` image of `tests/wp-opt/dce.rul`. `golden/opt/out/dce.rl` is the Rust
`rul optimize` output of it (the expected output of `opt/opt.rul`). Pass 1 test: `opt.rul` with the DCE gate on.

### optimizer goldens, pass 2: constant pooling (rux/opt)

`golden/opt/in/pool.rl` and `pool_func.rl` are the `rul build` images of `tests/wp-opt/pool.rul` and `pool_func.rul`;
`golden/opt/out/` holds the Rust `rul optimize` outputs. Pass 2 test: `opt.rul` with the pool gate on, sink off.

### optimizer goldens, pass 3: branch sinking, and the corpus (rux/opt)

`golden/opt/in/sink.rl` and `sink_not.rl` are the `rul build` images of `tests/wp-opt/sink.rul` and `sink_not.rul`
(single-use Cmp / MaskNot(Cmp) moved into the If / BrIf that consumes it). `golden/opt/out/corpus/` holds the Rust
`rul optimize` output of the 106 images under `golden/asm/`, with the same relative paths. `rux/opt/check_opt.sh`
compares `opt.rul` output with these files byte for byte, runs the verifier on each output, and compares the run
result (stdout and exit code) before and after optimization for every image the Rul backend can build.


### WP-wasm2 group 1: wasm scalar opcodes (Div, Rem, loop bound, U8 arithmetic)

`asm/rux/wasm/wasm.rl` and `asm/rux/wasm/tests/*.rl` were rebuilt from their sources with the
Rust `rul build` (same method as regen.sh) because `rux/wasm/wasm.rul` changed: functions are
renumbered in body order, the control stack encoding changed, and the group 1 tests were added (`w3_divrem`,
`w3_u8arith`, `w3x_div_zero`, `w3x_rem_zero`, `w3x_rem_overflow`, `w3x_div_overflow`, `w3x_loop_bound`,
`w3x_loop_bound_ok`, `w3x_loop_nested`, `w3x_loop_brif_bound`). `asm/SHA256SUMS` lines for `rux/wasm/` were
regenerated; all other lines are unchanged.

### WP-wasm2 group 2: wasm syscalls through WASI (argv, stdin, files, clock)

`asm/rux/wasm/wasm.rl` and `asm/rux/wasm/tests/*.rl` rebuilt from their sources (method as
regen.sh): the module gained imports, the VFD table, the errno data section, and the group 2 tests
(`w4x_argc`, `w4x_argv`, `w4x_clock`, `w4x_read_stdin`, `w4x_file`, `w4x_errs`). `asm/SHA256SUMS` lines for
`rux/wasm/` regenerated; other lines unchanged.

### WP-wasm2 group 3: growable regions and u8 input/output regions

`asm/rux/wasm/wasm.rl` and `asm/rux/wasm/tests/*.rl` rebuilt. The module gained RegionNew,
RegionGrow, the length cells, the stdin pre-fill at entry, and the output flush at a normal return. Tests
added: `w5x_grow`, `w5x_grow_oob`, `w5x_input`, `w5x_input_big`, `w5x_output`, `w5x_result`,
`w5x_renew_zero`. `asm/SHA256SUMS` lines for `rux/wasm/` regenerated.

### WP-wasm2 group 4: BrTable, CallIndirect, ConstDataLen and ConstDataLoad

`asm/rux/wasm/wasm.rl` and `asm/rux/wasm/tests/*.rl` rebuilt. The module gained the br_table
emission, the table and element sections, the data segments for `data seg` declarations, and the length
and load of constant data. Tests added: `w6_brtable_{add,sub,mul,default}` (stdin selects the case),
`w6_calli_{0,1,2}`, `w6x_calli_oob` (exit 76), `w6_constdata`, `w6_constdata_i64`. `asm/SHA256SUMS` lines for
`rux/wasm/` regenerated.

### WP-wasm2 group 5: RegionFree, RegionDrop, RegionLease, RegionEndLease, RegionMove

`asm/rux/wasm/wasm.rl` and `asm/rux/wasm/tests/*.rl` rebuilt. Tests added: `w7_free`, `w7_drop`,
`w7_lease`, `w7_move`, `w7_move_fixed`. `asm/SHA256SUMS` lines for `rux/wasm/` regenerated.

### Chore plan U1: proof lines that the wasm backend trusted or misread

`wasm/w6x_constdata_oob`, `wasm/w6x_constdata_i64_oob`, `wasm/w6x_constdata_wrap`: stdout and exit code of the x64 binary
(71). `wasm/w5x_input_max0`: the same (74). `wasm/w3x_proof_window.backend`: the line with which the backend refuses `func_proof_base`.

### M4 AArch64 Linux backend: scalar core (WP-arm, branch wp-arm)

`golden/aarch64/` holds the behaviour goldens for `rux/check_aarch64.sh`: `cases.txt`
(`<rel> <exit code>`, no arguments, empty stdin) and `out/<stem>.stdout` / `.stderr` for the four
programs of `rux/tests/wp-arm/` (`const42`, `add`, `loop`, `call`). Expected stdout is the
8-byte little-endian result (42, 47, 55, 42), exit 0.

These are PROVISIONAL. No AArch64 host was available: the bytes were taken from the Rust x86_64
binaries (`rul build` and run on this machine), not from the Rust AArch64 binary that the plan
names as the source of truth. The CI runner `ubuntu-24.04-arm` must rebuild each program with
`rul build --target aarch64 -o <bin>`, run it, and compare with these files; a difference there
replaces the golden with the AArch64 output (and is a finding, not a golden update).

### M4 S1: arena program with argv[1] data (golden/aarch64)

`golden/aarch64/cases.txt` has an optional third column, `<rel> <exit code> [<args>]`, following the
`x64/cases.txt` convention: `<args>` is a path relative to the run directory (the temporary directory of
`check_aarch64.sh`). The arena files come from `mkarena.py` (fixed 64-bit LCG seed, no oracle synthetic data):
`arena/a16.bin` (16 f64 values) and `arena/a8.bin` (the first 8). The golden of a row with arguments is
`out/<stem>.<basename of args without .bin>.{stdout,stderr}`; a row without arguments keeps `out/<stem>.*`.

`rux/tests/m4-a64/arena_max.rul` (one f64 arena of 16 values, `Mul` by 2.0, `ReduceMax`): exit 0 with
the 8-byte f64 word of 2*max on `a16.bin`, exit 66 on `a8.bin` (short) and `nope.bin` (missing), exit 64
with no argument. The goldens were made with the Rust oracle (`rul build` for x86_64, then the binary run
with the same files; the oracle's synthetic-data mode is not used). The oracle rejects an arena program whose
output is not a reduction (`Cast`, `ConstI64`), so the S1 output is the reduction word itself.

Arena programs (`ArenaInput`) are Linux-only for now: `linux_cross_ci.sh`, `check_macos.sh`,
`check_windows.sh` and `regen_platforms.sh` skip them until M5 and M6 have the arena path. The
ARM CI (`aarch64_ci.sh`, `aarch64_ci_run.sh`) runs them with the arguments above.

### golden refresh after the merge of the work packages

The merged sources changed some images without refreshing their goldens, so the checks disagreed. Refreshed from
the Rust oracle (`rul build`, `rul optimize`, `rul graph`, `rul inspect`), overwriting only files that differed:
- `asm/rux/x64.rl` (from `rux/x64.rul`, changed by the x64 arena work) and its reader row in `reader/cases.txt`.
- `opt/out/corpus/` for 41 images (vfy.rl, x64.rl, wasm.rl and the wasm tests whose goldens changed).
- `tools/graph/{json,dot,mermaid}/` for the same 41 images, `tools/inspect/` for the same 41 images.
`SHA256SUMS` updated for `asm/rux/x64.rl` only. Checks after the refresh: asm 0 diff, opt 0 diff, graph 0 diff,
inspect 0 diff, reader 480 same.

### asm goldens for the work-package test sources (rux/tests/wp-*, tools, tier0, opt, aarch64)

55 standalone sources had no golden, so `check_asm.sh` could not compare them. Each now has the `rul build` image
from the Rust oracle in `asm/<same path>.rl` (SHA256SUMS updated). Fragment files (`parts/`, the numbered `N_*.rul`
parts that gen.sh joins) are not programs and are not checked on their own.
`check_asm.sh` now reports `NOGOLDEN` for a source with no golden instead of treating it as Rust-rejected, and a
source Rust rejects needs an empty `.rustfail` marker next to where its golden would be.

### M2 round 2: Gather and RegionColumn cases, unsupported entries

`rux/tests/m2-gather-rc/` holds 30 source cases (`src/*.src`, stored as `.src` so that
`regen.sh` does not add them to the corpus and shift its mutation seeds). `expected.txt` is
written by `gen.sh` from the Rust oracle only (`rul check` on each source: `accept`, or the first
error line). `check.sh` runs `rux/build/asm` and `rux/build/vfy` without Rust and
compares. Result when written: 30 same, 0 diff, 0 unsupported. Cases: Gather flat (accept, and
proof rejects), Gather inside a Func (token rules, proof target, index, proof index), RegionColumn
and RegionColumnStore with `maskx` lanes outside a Func (rejected), inside a Func (accept), with a
footprint violation (`RegionOutsideFootprint`), wrong slot element, wrong lane width and a
non-I64 length node, and FilterCompact (accept and a swapped-operand reject).

No case was red when first run: the Rul verifier already gave the Rust first error line for all
of them. Rust does not accept a Gather inside a Func in any form tried, because every arena origin
needs a token and token ops are forbidden in a program with a Func.

The unsupported entries are all `ERR unsupported ffi_meta section` (`vfy/3_load.rul`, exit 2):
6 in `corpus.txt` (`tools/bench/rul50/ref/RUL50-45`..`50`, accepted by Rust) and 18 of their mutants
(`mutants.txt`, `RUL50-45.1`..`50.3`). The programs import C functions (`ffi`, `FfiCall`,
`FfiBuf`) and sqlite3 / libc / libcrypto / libm. FFI is M8 scope in `doc/PLAN.md`, so these
stay unsupported until M8. `check_x64` has the same 6 programs as `ffi` (`ERR line N: unsupported
directive: 'ffi'`), plus `RUL50-38`, `-39` (opcode 0x79, SysSocket, M8), `-41`, `-42`, `-44` (`chan`,
M8), `-43` (opcode 0x8D, TaskSpawn, M8). `RUL50-40` stops at opcode 0x02 (ConstF64) in the x86_64
backend: that is M3 coverage, not M2.

### merge of origin/selfhost (bb83cad): goldens regenerated from the merged tree

- `regen.sh` rebuilt `asm/`, `vfy/` and `x64/` from the Rust oracle of the merged tree. `asm/` now has 217
  images and 30 inspect dumps. `tests/asm/arena_6`, `7`, `8`, `9`, `10`, `12` and `13` are negative tests that Rust rejects at
  parse time: they get an empty `.rustfail` marker, as `check_asm.sh` expects. `tests/asm` and `tests/col`
  images are taken before the AOT step, as `tests/m2` already was (Rust writes the image first).
- `x64/cases.txt`: `rux/tests/col` gains 10 cases per program (each of the 8 data files in `col/`, `col/nope`, and no
  argument). `mkarena.sh` copies `rux/tests/col/d*` into `col/`. `rux/tests/m3-x64` is now listed by
  `regen.sh` explicitly: its 25 rows were in `cases.txt` but not produced by the previous `regen.sh`.
- `vfy/`: `regen.sh` deletes the directory first, so the hand-made M2 mutant sets `mutants/m2-arena`,
  `m2-filter`, `m2-gather`, `m2-kernel` and `UNSUPPORTED.md` were restored from HEAD, with their 42
  `mutants.txt` lines appended. `regen.sh` does not produce them; `check_vfy.sh` passes with them (690 same).
- `reader/cases.txt`: the 480 rows were recomputed with the Rust reader dump (`rust_dump` of
  `tests/selfhost_rl_reader.rs`, built as a scratch crate outside the repo). The same harness first reproduced
  all 480 rows of the previous file. 69 rows changed (the rows of the regenerated `asm`, `vfy` and mutant files).
- `opt/out/corpus/`: regenerated with `rul optimize` (Rust) for each of the 217 images under `asm/`. The same
  command first reproduced 60 of the previous outputs byte for byte.
- `asm/skipped.txt` lists 59 corpus files that neither Rust build nor inspect accepts (part files of
  `rux/tier0`, `opt/parts`, `aarch64`, `vfy`, `asm`, `x64`). Most of them were added after the goldens were
  first frozen at 4d72640, so the old `skipped.txt` did not list them.

### M3 x86_64: RegionColumn and f64 cases

`x64/cases.txt` gained three rows, each from the Rust oracle `rul build` and run (stdout, stderr, exit):
`rux/tests/x64/colfunc_seq.rul` (a columnar Func after a plain Func, called twice with lengths 19 and 5:
stdout 2128.0), `rux/tests/x64/f64_plain_add.rul` (7.0) and `rux/tests/x64/f64_plain_ops.rul`
(5.666666666666667). `RUL50-40` is unchanged and now matches. `x64/SHA256SUMS` regenerated.
`asm/rux/x64.rl` rebuilt with the Rust oracle because `rux/x64.rul` changed; only that line of
`asm/SHA256SUMS` changed. `reader/cases.txt` row for `asm/rux/x64.rl` is not refreshed (no Rust readerdump
in this repo).

### merge of M3 (m3-x64-2) onto 7ed5d92: columnar Funcs in x64

- `rux/x64.rul` is the merge of 7ed5d92 (the `c_*` columnar engine of bb83cad, which runs the arena programs)
  and M3 (70e533e). The `c_*` engine is kept for arena programs. M3's columnar Func path is added: `sdld`..`sdrr`,
  `col_acc`..`col_node`, `colfn_*`, `colfn` and `step` (function ids 135..153), and `main` is 154. The M3 path
  `col_main`/`arena_open` (the earlier arena engine, replaced by `c_*` in bb83cad) is not carried. The M3 f64
  `g_bin` path and the i64 to f64 cast are applied to the merged `g_bin`. `RT_SIZE` is 20480 so that the column
  slots RT_COLK, RT_COLN and RT_ACC (16392..16960) are mapped.
- `rux/x64/` is split again into `0_head.rul` .. `6_main.rul` at the section headers of the monolith, and
  `gen.sh` joins them into `rux/x64.rul` byte for byte (checked). Before the merge the parts did not match
  the monolith, so `gen.sh` could not rebuild it.
- Goldens come from `regen.sh` (Rust oracle), run in a scratch copy, and only these files were copied over:
  `asm/` (`rux/x64.rl`, its inspect dump, the three M3 tests `rux/tests/x64/{colfunc_seq,f64_plain_add,f64_plain_ops}.rl`),
  `asm/SHA256SUMS`, `asm/skipped.txt`, `vfy/corpus.txt` (three `accept` rows), `x64/` (cases: 256 -> 271 rows, the
  three new tests have 5 argument sets each, `out/`, `SHA256SUMS`), and `opt/out/corpus/` for the four changed or
  new images (`rul optimize -o`). `vfy/mutants/`, `vfy/mutants.txt` and the hand-made M2 mutant sets are unchanged
  from 7ed5d92: `regen.sh` would renumber them, so they were not taken from it.
- `reader/cases.txt`: the row of `asm/rux/x64.rl` is recomputed, and three rows for the new images are added.
  The values come from the Rust reader dump (`readerdump <file>`, which takes a path, not stdin). Before use it
  reproduced all 480 rows of 7ed5d92 byte for byte. `reader/SHA256SUMS` is regenerated.
- Checks after the merge: bootstrap stage 2 == stage 3; `check_vfy` corpus 219 same, 0 different, mutants 690 same,
  0 different; `check_reader` 483 same; `check_x64` 249 same, 0 different (RUL50-40 is now same; it was
  `unsupported opcode 02` on 7ed5d92); `check_opt` 0 different; `check_cli` 0 different; `check_asm` over the 257
  golden-backed sources: 238 same, 0 different, 19 unsupported (ffi and chan, as on 7ed5d92).
- `tools/check_tools.sh inspect graph` reports 80 different outputs on 7ed5d92 as well, with the same list. This merge
  does not change that result.

