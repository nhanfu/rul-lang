# Port group B: the last four Rul sources outside selfhost/tests

Branch rux-port-rest. The four sources are not under selfhost/: desktop_core.rul is in
examples/desktop_host/rul_core, csv_kernel.rul in perf/v0_7_exit, http_kv_server.rul in
perf/v0_8_exit, sqlite_service.rul in perf/v0_9_exit. Each is ported with the same pattern as the
earlier ports (8c3ec3b, 8c9231a, 169de84): a .rux replaces the .rul (git rm of the .rul), and the
native binary of the .rux is compared with the output of the program before the port.

Decisions of the lead (brief, final): D-B1 desktop_core buffer parameters on c_export are added to
the x64 backend (no ISA or verifier change). D-B2 csv_kernel SelectZero and ReduceMin lowering in
the x64 kernel path. D-B3 http_kv_server keeps the 16-channel limit and passes spawn arguments as one
record or region (spawn arity is not changed). D-B4 sqlite_service supports sys_accept with the
region argument form of the original; if that needs a language change, stop and report the blocker.

## csv_kernel (D-B2): done

Red: `selfhost/check_csv_kernel.sh` (new) builds csv_agg.rux with stdlib/io.rux and the kernel
module, then vfy and x64 to a native binary, and compares its output with a Python reference on
nine generated CSV files (empty, 1, 3, 9, 16, 100, 5000 rows, all flags 0, all flags 1). Before the
fix: `FAIL: x64: ERR unsupported opcode 15 at node 00000487` (0x15 is SelectZero).

What the x64 code does now (selfhost/x64.rux):

- `colfn_kind`: ReduceMax and ReduceMin are kind 2 (folds of the columnar Func, like ReduceSum);
  SelectZero is kind 1 (element). They were kind 3 (unsupported) before.
- `colfn_check`: SelectZero checks both its mask operand and its value operand; ReduceMax and
  ReduceMin check their operand like ReduceSum.
- Pass 5 (accumulator start): ReduceSum starts at +0.0, ReduceMax at -inf (-4503599627370496),
  ReduceMin at +inf (9218868437227405312). These are the oracle's redinit (tier2.rux).
- A RegionColumn of a mask or u8 region (`res(slot) == 1`, a bool region) was loaded as 8-byte f64
  elements at stride 8. Now it is a zero-extended byte load at stride 1. This was the reason for the
  wrong active_rev: the flag column read the bytes of neighbouring rows. Bool regions in a kernel
  fn are read through `col4`/`col` as maskx4/maskx8 (rux.rux lower_rcol), so this is the only
  width that matters.
- Operation semantics: SelectZero is `value AND -mask` (mask 0 or 1), the oracle's
  `if exa == 1 { exb } else { 0 }`. The element min and max use minsd/maxsd with the accumulator
  as the destination: `minsd(a, b) = a < b ? a : b`, which is tr::fmin(a, b) of tier2.rux and
  tier0.rux exactly, and the same for max.

Port: perf/v0_7_exit/csv_kernel.rux. Rux needs an entry fn or an export fn in a file of kernel fns
(rux.rux K_S541), and `export kernel fn` is not a form. So the three kernels are `kernel fn`s named
csv::active_rev_col, csv::min_price_col, csv::max_price_col, and the three exported names
(csv::active_rev, csv::min_price, csv::max_price) are `export fn`s that call them, with the region
effects of the .rul exports. The kernels declare their effects explicitly (inferred effects were
`owned` on all four slots and did not match the leased wrapper). The export table therefore has
three more names (the _col kernels). csv_agg.rux imports the three exported names unchanged. The
regions keep the .rul slots 0..3 and bounds; csv.flag stays a bool region.

Differential (the new binary against the reference): check_csv_kernel 9 same, 0 different, with the
.rul module (before the port) and with the .rux module (after it). The .rul module was compiled by
the same path; no Tier 0 or Tier 2 run of the program is possible (tier0: SelectZero unsupported;
tier2 needs the arena data of the driver).

Known difference, not exercised by csv_agg: the x64 fold uses eight lane accumulators (as the AVX2
kernel does) and tier2 folds one accumulator in element order. For values without NaN the two give
the same result, except possibly the sign of a zero (csv prices are parsed digits, never NaN or -0).
An empty column is never passed to a kernel by csv_agg (it prints the zero line first).

Gates after this change (from the worktree): bootstrap stage 2 == stage 3 (305263 bytes); check_rux
112/0; check_rux_coverage fail=0 (rows 137); check_vfy corpus 217/0, mutants 684/0; check_x64
291/0 (fixpoint ok); check_cli 115/0; check_summary 1172 same, 0 different, 52 unsupported (was 1173
and 51: the csv_kernel.rul path is gone); tier0 30/0 and tier0_f64 20/0; check_bench 83/0;
check_issue 199 same, 47 different, 69 unsupported (unchanged; the 47 are the pre-existing ones).

## desktop_core (D-B1): not ported yet (status)

- Import contracts: desktop_core.rul declares region effects for slot 0 only (for slab::free,
  slab::offset, slab::live_count) where the lowered stdlib/slab.rux also touches slab.data (slot 1).
  Linking against the current stdlib fails with RUL-E078 on slab::free. The three missing effects
  were added to a local copy as proofs 137..139 (new numbers at the end, no renumbering), and the
  link then passes. That copy was reverted (not committed); the port must carry this fix.
- Shared build of the same program: `x64 --shared` reports `ERR unsupported program shape 1f`
  (bad_shape 31). A minimal reproducer also fails: `region inbuf: u8 slot 0` and
  `export fn f(n) effects(slot 0 leased->leased) @c_export("f", "buf_ro(0),i64", "i64")` gives
  the same error, so the cause is the CallerBuf export, not the stdlib. Scalar shared exports build.
- Not found: which code path raises 31. The only literal 31 is in cg::c_phase, which is reached only
  from cg::c_main (under colm). A debug marker in c_main did not fire for the buffer image, so the
  path is still unknown. A change to cg::c_is (shared images are not columnar) did not remove the
  error and was reverted.
- Still to do: the CallerBuf wrapper in sh_wrap (pairs of C registers, leased/owned region binding,
  null and overlap checks, status < 0 without running nodes), the Rux port (1185 lines), and a C
  host harness (cc is available) for differential tests.

## http_kv_server (D-B3): blocked (status)

- The original .rul links and vfy accepts it, but no backend runs it: x64 reports
  `unsupported opcode 8c` (ChanBindEventfd), tier0 reports `unsupported opcode 8b` (SysEventfd).
  Without a reference output the port cannot be differential-tested, so it is not ported.
- The 17-channel and spawn arity errors are real (`too many channels (16 at most)`,
  `wrong number of arguments for spawn`), but the program never reaches them.
- Unblock: x64 and tier0 lowering for SysEventfd (0x8B) and ChanBindEventfd (0x8C), or a reference
  run on another machine.
