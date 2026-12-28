# Port of the RUL50 reference programs to Rux

Goal: every program of `tools/bench/rul50/ref/` (RUL50-01 to RUL50-50) written in Rux, differentially checked
against the `.rul` original, with the programs the Rux front end cannot express left as `.rul` and the cause
recorded here. Check: `tools/bench/rul50/check_rul50.sh`.

## Result

- 50 of 50 programs ported. `tools/bench/rul50/ref/RUL50-NN.rux` is the source; the `.rul` originals are removed
  (each batch of ten is one commit).
- Left as `.rul`: none. The Rux front end expresses every program: arenas and the columnar pipeline (01-10),
  regions and loops (11-30), recursion with `DIVERGE` (17), a columnar kernel over an f64 region (40),
  sockets (38, 39; epoll in 39), channels (41, 42, 44), task spawn and join (43, 44), region drops and moves
  (25, 42), and C calls through `extern` with `ro`/`mut`/`nul` (45-50: libc `strlen` and `memcmp`, libm
  `hypot`, libcrypto `SHA256`, and SQLite in 49 and 50).
- Three programs are not byte-for-byte the same Rux text as the original (25, 38/39 `sys_accept`, 40). Their
  outputs are the same; the differences are listed below.

## Check

`tools/bench/rul50/check_rul50.sh` prints `cases: N same, M different, K unsupported`. For each program:

1. **Golden case**: the argument list and exit code of `rux/golden/x64/cases.txt` (stdin
   `rux/golden/x64/stdin.txt`, arena inputs made by `rux/golden/mkarena.sh`). The oracle is the
   frozen Rust output in `rux/golden/x64/out` (the `.rul` built now with `rulc` while the `.rul` exists).
   50 cases.
2. **Extra cases** (the golden set alone is too weak, see below):
   - arena programs (01-10, argument `arena/a8.bin` or `arena/a16.bin`): four other f64 inputs,
     `tools/bench/rul50/inputs/arena{8,16}_a0..a3.bin` (negative, fractional, zero and large values). 40 cases.
   - the other programs without arguments (11-15, 16-37, 40-50): sixteen stdin payloads
     `tools/bench/rul50/inputs/e0..e15.bin`, each at most 16 bytes (many programs declare a 16-byte input region,
     among them 16, 17, 18, 22 and 49).
     e8..e11 start with the bytes 0..3 so that every arm of the switch in 22 runs. 640 cases.
   The oracle of an extra case is `tools/bench/rul50/extra_oracle.txt`: one line per case, `NN key exit hex`, recorded
   (`check_rul50.sh --record`) from the `.rul` built with `rux/build/rulc` before the `.rul` was removed.
   These expected outputs are not from the Rust toolchain; they are the selfhost `rulc` output of the original.
   The Rust oracle is not run on these inputs.

Result: `cases: 730 same, 0 different, 0 unsupported`.

Since 2026-12-28 (chore plan G3): `cases: 647 same, 83 guarded, 0 different, 0 unsupported`. `rulc` refuses a program
with an unproved index, range or allocation, so 14 programs (16, 17, 19, 25, 26, 30, 32, 38, 39, 40, 43, 44, 45, 47) got guards.
Where the original stops with trap 71 or 74, twelve of them now end with `sys_exit(2)`; those cases are listed in
`tools/bench/rul50/guarded.txt`. Every other case has the same output and exit code as before.

Later the same day (`@bound` and the index of a function table are proved, D-P109 and D-P114): `cases: 635 same, 95 guarded, 0
different, 0 unsupported`. RUL50-23 tests its input too: 2 cases of trap 71 and 10 cases of trap 76 (index outside the function
table) end with `sys_exit(2)`. RUL50-16 tests `n` before the loop and stops with trap 70, as before; RUL50-25 only got a loop test.

### Why the extra cases

- The golden stdin is 19 bytes. The programs with a 16-byte input region (16, 17, 18, ...) stop at the region
  bound with exit 74 before the logic runs: RUL50-18 exits 74 on the golden stdin and 0 on a 16-byte payload.
  With the golden set alone, these cases compare two identical failures.
- The golden set has one argument list per program. RUL50-38 and -39 echo `argv[1]` to stdout; the first port
  wrote it to fd 2. `rux/check_m8.sh` (cases 2 and 3 of those programs) caught it; it is fixed.
- Mutation checks, run by hand: a `sub` turned into `add` in RUL50-22 is caught by payload e9; a `max` turned
  into `min` in RUL50-05 is caught by arena case a2 and a3. Both programs pass again once restored.

## Ports that are not the same text as the original

Each of these has the same output and exit code in every case above. The reasons:

- **RUL50-25**: the original ends after the sum of `dst` and returns. Rux's verifier rejects a return while a
  region is moved, so the port adds `move(dst, src)` and `new(dst, 0)` after the sum. The result is computed
  before those statements, and nothing reads the regions after them.
- **RUL50-38, RUL50-39** (`sys_accept` and `sys_recvfrom`): Rux has no `none` form for the peer address of
  `sys_accept` (the `.rul` passes `b=none`). The port passes the `addr` region at offset 0 with flags 0, so the
  kernel writes the peer address there. `addr` is not read after `accept`, so the output is the same.
  RUL50-38 also writes its received bytes to fd 1 (stdout), as the original's `SysWrite a=$one` does.
- **RUL50-40**: `col` of an f64 region lowers to `f64x8` lanes; the original uses `RegionColumn f64x4`. The
  summed values are byte values converted to f64 and doubled, summed over at most 64 elements. Every partial
  sum is an integer below 2^53, so the sum is exact and the grouping of lanes cannot change the result for any
  input.
- **RUL50-42**: the entry function has an `effects(...)` annotation (the footprint of the three regions and the
  channel). The original has no `Func` and no `func_region_effect` proof; Rux writes the proof from the
  annotation. Behaviour is unchanged.
- **RUL50-45, -49, -50** (C calls): the original's `ptr_nul` argument is written `nul(...)`. The NULL pointer
  of the original (`off=-1, len=0`, the ISA sentinel of `ptr_ro` and `ptr_mut`) is written `ro(r, -1, 0)` or
  `mut(r, -1, 0)`; a bare `null` is rejected in a pointer position.

## Gates

The brief said no gate reads `tools/bench/rul50/ref`. Three do, through golden indexes:

- `rux/check_x64.sh` reads `rux/golden/x64/cases.txt` rows that name `tools/bench/rul50/ref/RUL50-NN.rul`.
- `rux/check_m8.sh` reads `rux/golden/m8/cases.txt` rows for RUL50-38, -39, -41 to -44.
- `rux/check_summary.sh` reads `rux/golden/check/summary.txt` (100 rows).

Changes:

- `check_x64.sh` and `check_m8.sh`: a row that names a `.rul` which is gone, while a `.rux` with the same
  stem exists, runs the `.rux` (lowered by `rux`, as the existing `.rux` rows do). The output is compared with
  the same golden stdout and exit code. The golden files are not changed.
- `check_summary.sh`: unchanged. Its 100 rows for the ported programs compare `vfy --summary` of the `.rul` text
  (node count, cost, fg); a Rux lowering has other node counts, so the rows cannot match without re-blessing the
  golden, which the brief does not allow. Those rows now count as unsupported (the source is gone). Before:
  1169 same, 0 different, 40 unsupported. After: 1069 same, 0 different, 140 unsupported.
  Open: whether to re-bless these rows to the Rux lowering (a decision for the owner of `check/summary.txt`).

Other gates, after the change:

| Gate | Result | Baseline (before) |
|---|---|---|
| `sh rux/bootstrap.sh` | ok, stage 2 == stage 3 | ok |
| `check_vfy.sh` | corpus 217 same, 0 diff; mutants 684 same, 0 diff | 217/0, 684/0 |
| `check_x64.sh` | 291 same, 0 different | 291/0 |
| `check_cli.sh` | 115 same, 0 different, 15 unsupported | same |
| `check_summary.sh` | 1069 same, 0 different, 140 unsupported | 1169 / 0 / 40 (see above) |
| `check_bench.sh` | 83 same, 0 different, 11 unsupported | same |
| `tier0/check_tier0.sh` | 30 same, 0 different | 30/0 |
| `tier0/check_tier0_f64.sh` | 20 same, 0 different | 20/0 |
| `check_issue.sh` | 199 same, 47 different, 69 unsupported | 199 / 47 |
| `check_m8.sh` | 26 same, 0 different | 26/0 |
| `check_rul50.sh` | 730 same, 0 different, 0 unsupported | new |

`check_issue.sh` exits 1 at its baseline (47 different), as before. `check_tools.sh` (`unknown tool inspect`) and
`check_rux_comments.sh` (`x64.rux`, `rux.rux` lost comment lines) fail at HEAD too: `check_tools` lists an
unknown tool in its default arguments, and this change does not touch `x64.rux` or `rux.rux`.

## Not changed

- The golden files (`rux/golden/**`), `.github/workflows`, the compiler and the Rux sources of the tools.
- `rux/golden/README.md` still names `tools/bench/rul50/ref/RUL50-NN.rul` in its table; it describes the frozen
  Rust output, which is unchanged.
