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

## desktop_core (D-B1): done

Port: examples/desktop_host/rul_core/desktop_core.rux; desktop_core.rul is removed (git rm).
Check: selfhost/check_desktop_core.sh (new). Red before the fix: `FAIL: oracle build --shared:
rul-selfhost: ERR unsupported program shape 1f`. Green: `desktop_core: 27 calls, subject == oracle`.

Oracle (decided): the original desktop_core.rul (read from commit f2c0d9f, the last commit with the
file), linked with `rul link --shared` against the stdlib lowered from stdlib/*.rux, and built with
`rul build --shared`. The oracle is that .rul with
three lines added (the proofs 137..139: `func_region_effect` slot 1 for slab::free,
slab::offset, slab::live_count; without them the link fails with RUL-E078, since the stdlib slab
touches slab.data). Both libraries are loaded by a C harness (cc) and given the same 27 calls: JSON
command sets, request bodies, HTTP responses, and the buffer contract cases (empty, null, null with
bytes, too short, overlapping). The status, the bits and every output buffer must be identical, the
first JSON total must be 1750, and the contract cases must give -1 (null) and -4 (overlap). Why this
oracle: the .rul is the program's own statement of behaviour and the Rust reference is not runnable
here. Limit: the oracle and the port share the x64 backend and the stdlib, so a fault common to both
is not seen.

x64 fix (selfhost/x64.rux, the shared-library section; no ISA or verifier change):
- The shape 1f came from main, not from cg::c_phase: `rbad = rhas && shp` refused every declared
  region in a shared image (bad_shape 31). Now only input and output regions are refused.
- sh_regs (called by sh_init): the descriptors of the declared regions as the executable's start-up
  writes them (base = fresh mapping, len = min, max, element size).
- sh_cdisp: the C argument of each export parameter. A buf_ro or buf_mut takes two integer
  registers (pointer, byte length).
- sh_checks, before any node runs: -1 null pointer with bytes; -2 pointer or length not a multiple of
  the element size (checked for 8-byte elements; u8 has none); -3 element count outside the region's
  min..max; -4 two buffers overlap or their range wraps. More than six integer argument registers
  is shape 55.
- sh_bind: the region's base and len (in elements) are set for each call.
- sh_args: the scalar parameters go to RDI, RSI, RDX, RCX in order; buffers are not Rul arguments.
  Scalars beyond four are still not passed (unchanged).
- Not done: the RFC's runtime limits on leased buffers (no grow or free). The wrapper does not
  enforce them; the port never grows or frees them.

Imports: the port declares each import with `effects(...)` (`import fn slab::free(h: i64) -> i64
effects(slots 0,1 owned->owned)`), which rux turns into `func_region_effect` proofs. The slab
imports carry slot 1 (the three added proofs). The other imports and the three exports carry the
footprints of the .rul proofs 51..136 (the export effects give slot 15 leased, the rest owned).

Port notes: the three node functions 27, 28, 29 are the three c_exports, with the same order of
side effects (slab allocation order decides the handles) and the same region slots. The constant
text (82 bytes, `desk_text`) is copied at the offsets the .rul uses: json.out at 0, 32, 64, 96, 128
and httpc.scratch at 0, 32, 64, 96. The 32-byte header of apply_json_cmd is written by put64.
Observed behaviour (identical in the oracle): a delete_id that matches an item deletes it and the
total excludes it (the first JSON gives 1750; with delete_id 2 it gives 500).

Not verified: buffers with 8-byte elements (the desktop has only u8 buffers); shape 55; the max
bound (-3) and the min bound (the harness line is limited to 8 KiB, and the regions have min 0); the
Rust host (examples/desktop_host, cargo) was not run; the export table order is apply, build, parse.

Gates (worktree rux-rest, after this change): bootstrap stage 2 == stage 3 (318062 bytes x64);
check_x64 291/0 (fixpoint ok); check_vfy corpus 217/0, mutants 684/0; check_cli 115/0; check_csv_kernel
9 same, 0 different; check_m7 all PASS; check_rux 197 pass, 0 fail; check_desktop_core green.

## http_kv_server (D-B3): ported, check green for workers=1

Status: `perf/v0_8_exit/http_kv_server.rux` is written and compiles; `selfhost/check_http_kv_server.sh`
prints `http_kv_server: 27 same, 0 different` (17 workers=1 scenarios, 8 CLI cases, and a start-up check
for workers=2 and 4). `perf/v0_8_exit/http_kv_server.rul` is removed with `git rm`.

Decisions:

1. Channels: 8 inboxes (one per worker; requests and responses share it, a response has 8 added to the
   op byte at envelope offset 16), plus start-up (i64) and gate (i64): 10 channels, within the 16 limit.
   The envelope pool of the .rul is dropped (it needs a region received back while it is moved).
2. Spawn argument: one packed i64, `worker id | workers << 8 | port << 16`. Spawn arity is unchanged.
3. Checker rule (`selfhost/rux.rux`, `G_MOVED`, per function body): no call while any region of the
   body is moved or dropped; a send moves its region; branches and loop passes must leave the same
   set. So the worker loop is: an inline `try_recv` (no call before it), all calls while `http.env` is
   owned, and the single `send` (or `drop`) as the last action. At most one envelope leaves per
   iteration. A second forward is deferred: the connection keeps its request bytes in rxbuf and the
   flag FL_FWD (16), and it is packed in a later iteration. Equal behaviour for workers=1, where no
   forward ever happens.
4. The stdlib packer `http::pack_shard_req` is not called. Its effect needs `http.env` moved at entry,
   and the verifier (`RegionTypestateMismatch`, "callee precondition") rejects an owned env at that
   call, while the Rux checker rejects a moved or dropped env. No call can satisfy both. The port writes
   the same envelope bytes inline (`http_kv::pack_req`, same header and the same 256/65536 limits).
5. `/shutdown` only sets the flag and queues the inbox close (`wst[10]`); the worker loop closes the
   inboxes at the end of that iteration, before the send/drop (a call under a moved region is refused).
6. Effects: the channel helpers declare `slot 22` only. Without an effect the verifier gives them every
   slot, which exceeds the footprint of a worker.

Runtime limit found (not a port bug; the original has it too): the x64 runtime runs tasks as
cooperative green threads on ONE OS thread, and main blocks in kernel `epoll_wait`, which never yields.
Spawned workers never run their loop: with workers=2 about half the connections time out, with 4
almost all do, and `/shutdown` does not exit (strace shows one pid). So the check runs the multi-worker
cases as a start-up check only (READY line, process alive). Multi-worker serving needs a runtime that
yields in `epoll_wait`; that is outside this port.

## sqlite_service (D-B4): done

Status: `perf/v0_9_exit/sqlite_service.rux` is written, `perf/v0_9_exit/sqlite_service.rul` is removed
(git rm), and `selfhost/check_sqlite_service.sh` is green: `sqlite_service: 16 same, 0 different`
against the original binary built from `360f169` (the check itself is unchanged).

What the port does, mirroring the decompiled original (`selfhost/build/decompile --compact` of the
linked reference, node functions 13..20 of the .rul):

- Same structure: one epoll loop over a 64-event batch and 32 connection slots, listener accept with
  `sys_accept(fd, 2048)`, per-slot rx buffer (128 KiB) and tx buffer (256 KiB), the same record of 8
  i64 fields per slot (fd, rx length, tx position, tx length, close-after-drain, shutdown, registered
  events, peer EOF; the comment at the head of the file names them), `EPOLL_CTL_MOD` to EPOLLOUT while
  a tx backlog exists and back to EPOLLIN when the rx side has room.
- The response bytes, the 503 `db busy` pair (keep-alive and close variants, copied from the .rul
  data group), the stats text `<count> <sum>\n` and the 65-byte hex answer of PUT are the same.
- The `/stats` path test is the .rul's `is_stats_path` (first space-delimited token of the request
  line is exactly `/stats`).
- Each `lease http.rx { }` around `parse_req` and `fmt_resp_rx_body`, and `lease sqlite.val { }` around
  SHA256, follows the .rul's RegionLease pairs.

Decisions taken on points the brief did not cover (D-B4 follow-up):

- D-S1. SHA256 is declared `extern "libcrypto.so.3" fn SHA256(ro, i64, mut) -> i64`. Rux has no void
  extern; the .rul's `ret=void` is replaced by an ignored i64 result. Same call, same buffers.
- D-S2. `sys_setsockopt` is written with the .rul's literal arguments: listener `(fd, 1, 1)`, accepted
  `(fd, 2, 1)`. The values are copied as they are; their meaning is the runtime's, not this port's.
- D-S3. The argument count is `sys_argc()` of Rux, which counts the user arguments (not argv[0]); the
  .rul's `SysArgc < 2` test becomes `sys_argc() < 2`, the same one-argument and no-argument exits.
- D-S4. Rux `@bound` is a checked loop limit (trap 70 when exceeded). The first draft had 65600 on
  the response copy in `append_tx` and on the request scan of `is_stats_path`; a 64 KiB GET answers
  65628 bytes and the run died with exit 70. Both bounds are now 131072 (the rx and tx buffer sizes).
  This is a bound on the loop, not a change of behaviour.
- D-S5. `break` in Rux leaves only the innermost loop, so the .rul's `Br 2`/`Br 3` exits are written as
  a flag (`backlog`) or as a return from the helper (`serve` returns the stop flag).

Verification beyond the check (scratch scripts in the job tmp directory, not committed): 10 extra
scenarios against the same reference binary, all same: pipelined requests on one connection, DELETE
of missing and present keys, PATCH and POST on known routes (405), 400 on a bad request line, a
`Connection: close` request, a stats call after writes, POST /stats, five concurrent connections,
64 KiB values with twelve pipelined GETs (787690 bytes of answers, the EPOLLOUT path), an empty
connection, a request split over two writes, and a POST /shutdown in the middle of a pipeline. A restart
test on the same database file: the value written before shutdown is read back and the stats match.
Not verified: the 503 `db busy` answers (they need a locked database), the EINTR and EAGAIN paths of
the epoll loop, and any run with more than 32 simultaneous connections.

D-B4 decision: no language change is needed. `sys_accept(fd, flags)`, the two-argument form, lowers
to `SysAccept a=$fd b=none c=none d=$flags`. That is the original's shape: `a=$sk b=none c=none
d=$ci` with `ConstI64 2048` (SOCK_NONBLOCK) as the flags. The premise of the brief that `d` is a
region is wrong: `d` is the flags value. The four-argument form `sys_accept(fd, region, off, flags)`
is the address form. Checked with `cat selfhost/rux/lib/net.rux probe.rux | selfhost/build/rux`.
The `none` probe failure in the brief came from writing `none` as a literal; the two-argument form
is the spelling.

Oracle: the original runs natively. `rul link svc.rul io.rul http.rul sqlite.rul --entry
sqlite_svc::main`, then `rul build`, with the original stdlib .rul files from the history commits
`2752496^` (sqlite.rul), `f0cd737^` (http.rul) and `918d333^` (io.rul). `rul run` of the original
does not work: the selfhost Tier 0 stops at `unsupported opcode 92` (FfiCall). The selfhost x64
build of the linked original succeeds (vfy and x64 exit 0), so the `stage-0 build failed` entry in
`selfhost/golden/x64/skipped.txt` is stale for the linked form. The server answers only after the
client half-closes the request (it reads to EOF), so the driver shuts down the write side.

Program facts (from the node text): argv[1] is the database path (at most 500 bytes) and argv[2]
the port (0..65535). argc below 3 exits 1. Exit codes: 2 open failed, 3 ledger init failed, 4 socket,
5 bind, 6 listen, 7 close failed at shutdown, 0 after POST /shutdown. READY is printed as `READY
<port>\n`. Routes: GET /health, GET/PUT/DELETE /kv/<key> (PUT answers the sha256 hex of the value),
POST /shutdown, GET /stats (answers `<count> <sum>`), 405 for a known route with another method, 404
otherwise, 400 and 413 from the request parser.

The differential is `selfhost/check_sqlite_service.sh` (16 same, 0 different). Stale references to the
removed `.rul` remain in the goldens, which were not re-blessed: `selfhost/golden/vfy/corpus.txt` (line 69),
`selfhost/golden/check/summary.txt` (line 619), `selfhost/golden/x64/skipped.txt` (line 13) and
`selfhost/golden/asm/SHA256SUMS` (line 69).

## Decisions on the open items after group B (lead, final)

- D-B5. Golden files that still name the deleted .rul paths (`golden/vfy/corpus.txt`, `golden/check/summary.txt`,
  `golden/x64/skipped.txt`, `golden/asm/SHA256SUMS`) are NOT re-blessed. The rule is that goldens are not changed to make
  a gate pass. check_summary reports 0 different with 1169 same and 55 unsupported; the drop from 1172 is only the paths
  that now resolve to unsupported. Revisit when the golden set is regenerated.
- D-B6. The checker rejects a call while a region is moved; the verifier needs `http.env` moved at function entry, so the
  stdlib `pack_shard_req` cannot be used. The port writes the envelope bytes directly (`http_kv::pack_req`). Accepted as
  a known language gap. Changing the checker or the stdlib is a separate decision.
- D-B7. http_kv_server is verified with workers=1 only. The x64 runtime runs cooperative tasks on one OS thread, and
  main blocks in epoll_wait, so workers do not serve while main waits. The original has the same limit. workers=2 and 4
  are checked at start-up only. Accepted for v1.
