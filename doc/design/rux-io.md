# Rux I/O and concurrency: spec v0

Status (plan closed, 2026-12-21; decisions in section 22): P1 met (section 11). P2 met on the stated gate, with cancel
protection narrower than section 6 (section 19, D-P2 in section 22). P3 met on the reading in section 18. P4 met on the
written gate only; the io-level event loop is not built (section 16, D-P4 in section 22). P5 DEFERRED (D-P5, section 22):
it needs a `std.io` import form that Rux does not have (section 20).
On x86_64 Linux, Io.threaded tasks are OS threads and run in parallel (D-P1, section 23).
Supersedes doc/design/rux-concurrency.md (branch rux-concurrency-spec, not merged). Implementation decisions are in
section 11; open questions are answered in section 10.

## 1. Decisions

- D1. `Io` is explicit. Any function that may wait, spawn or perform I/O takes `io: Io` as a
  parameter. Nothing is ambient. This follows Zig's `std.Io`.
- D2. The core language gains no concurrency syntax. `spawn`, `join`, `chan` and `worker fn` stay
  in core as a low-level layer (`std.task`) until `std.io` covers their use. Then they are removed
  from core in one step, with the tests moved to `std.io`.
- D3. Stackless coroutines are v2. Version 1 has no `async fn` state-machine transform.
- D4. Share-nothing. No shared mutable memory in v1. No `Mutex`, `Condition`, `Semaphore`,
  `RwLock`, futex or atomics, because Rul has no CAS, no fence and no futex opcode.
- D5. Fibers and green threads are not supported: Rul has no opcode for stack switching, and the
  verifier cannot follow a stack switch (S5 forbids FFI in workers).

## 2. Layers

| Layer | Contents | Where |
|---|---|---|
| Core | Type `Io` (a capability value), the `worker fn` marker, linear types, regions | Rux language |
| Low-level task | `spawn`, `join`, `chan`, `self`, `cpu_count` | core now, `std.task` later |
| Std io | `Io` interface, `Future`, `Group`, `Queue`, `Select`, `sleep`, file and network ops | `std.io` |
| Implementations | `Io.blocking`, `Io.threaded`, `Io.evented`, later coroutines | `std.io` |

## 3. The Io interface

`Io` is a value with a vtable, as in Zig. Operations:

```
io.async(f, args) -> Future(T)       // f may run now or later; never blocks the caller on spawn
io.concurrent(f, args) -> Future(T) | ConcurrencyUnavailable
                                      // f runs in parallel; the caller is never run inline
future.await(io) -> T
future.cancel(io) -> T | Canceled    // cooperative; see section 6
group.async(f, args)                 // result is owned by the group
group.await(io)                      // waits for all tasks of the group
io.sleep(duration, clock)
queue.put(io, value) / queue.get(io) // bounded; closed state as in Zig
select(io, sources...) -> index      // v1.1
```

The argument `f` is a named function marked `worker fn` when it runs on a thread. Arguments move
or copy as in rux-concurrency.md section 2.

## 4. Implementations

| Implementation | Behaviour | Mechanism | Phase |
|---|---|---|---|
| `Io.blocking` | One thread. `async` runs `f` immediately. `concurrent` returns `ConcurrencyUnavailable`. Deterministic. | Direct call | P1 |
| `Io.threaded` | Real threads. `concurrent` is parallel. At most 64 tasks are live at once. `async` does not run inline when all 64 are in use (section 23, D-P1j). | `TaskSpawn` 0x8D, `TaskJoin` 0x8E | P2 |
| `Io.evented` | One thread, event loop. Waits on file descriptors and channels. | epoll 0x79–0x84, `ChanBindEventfd` 0x8C | P4 |
| `Io.coroutine` (v2) | Stackless tasks compiled to state machines, run on `Io.evented` | Compiler transform | v2 |

`Io.blocking` is the test implementation. A program with no I/O must produce the same output under
`Io.blocking` and `Io.threaded`.

On x86_64 Linux the `Io.threaded` row is met as written: each task is an OS thread, so `concurrent` runs in parallel
(D-P1, section 23). Before D-P1 the x86_64 backend ran the tasks as coroutines on one thread, so `concurrent` was
concurrent but not parallel there.

## 5. Safety rules

These hold for every accepted program. Each has a negative test.

- S1. A region is owned by one task at a time (Rul typestate `Owned`/`Leased`/`Moved`).
- S2. A region passed to `group.async`, `io.concurrent` or a channel send is `Moved` in the caller.
- S3. `Future`, `Group`, `Queue` handles are linear: consumed exactly once. `Io` is not linear (L7).
- S4. A group's tasks all finish before the group's scope ends. Un-dropped regions are dropped at
  join. Results come back as values, never as shared references.
- S5. A `worker fn` may call an `extern` function only when it is declared `worker_safe` (RFC 2.3); any other `FfiCall`
  in a worker is rejected.
- S6. Sending on a closed queue returns `Closed`; receiving drains, then returns `Closed`.
- S7. Capacity is `1..=65536`. Out of range is an error from std, not undefined behaviour.
- S8. A `Future` that is neither awaited nor cancelled before its scope ends is a compile error.
- S9. `Io` cannot escape its scope. A value of type `Io` cannot be stored in a region that outlives it.

## 6. Cancellation

- Cancellation is cooperative. A cancel point is any `io` operation that can wait. Such an
  operation returns `Canceled` when the task was cancelled.
- `io.recancel()` after a handled cancel restores the signal.
- A cancel protection (blocked/unblocked) suspends cancel points for a region of code.
- The signal is carried by the group or future; no interrupt is delivered to a thread.

## 7. Mapping to Rul

| std operation | Rul |
|---|---|
| `Io.threaded` spawn | `TaskSpawn` 0x8D (requires `CAP_TASK \| CAP_DIVERGE`, 0x208) |
| join | `TaskJoin` 0x8E (0x208) |
| `self` | `TaskSelf` 0x8F (`CAP_TASK`, 0x200) |
| `cpu_count` | `SysCpuCount` 0x90 (0x200) |
| queue send/recv | `ChanSend` 0x85, `ChanRecv` 0x87, `ChanTrySend` 0x86, `ChanTryRecv` 0x88, `ChanClose` 0x8A |
| `Io.evented` waits | epoll 0x79–0x84, `ChanBindEventfd` 0x8C (`CAP_NET`) |
| `sleep` | `SysClockGettime` (clock capability) |

Thread model (D-P1, section 23): `TaskSpawn` creates an OS thread on x86_64 Linux and `TaskJoin` waits for its
end. The channel operations take the task table lock and sleep on a futex when they must wait. The opcodes and
their operands are unchanged, so the ISA and the verifier do not change.

`CAP_TASK = 0x200` is confirmed: doc/rul_spec_v1.md line 62 lists `CAP_TASK = 0x200`,
`CAP_DIVERGE = 0x08`, so `CAP_TASK | CAP_DIVERGE = 0x208`; rux/vfy.rux defines `CAP_TASK = 512`.

## 8. Phases and gates

- **P0. Spec.** This document, reviewed. Gate: review.
- **P1. `Io` and `Io.blocking`.** Gate: a program with no I/O gives the same output as its golden;
  a negative test for each of S1–S3 and S8.
- **P2. `Io.threaded`, `Group`, `Future`.** Gate: for every test program without I/O, output under
  `Io.threaded` equals output under `Io.blocking`; negative tests for S2, S4, S5, S9. Confirm the
  `CAP_TASK` value.
- **P3. `Queue` and `Select`.** Gate: S6, S7; `Select` tests for each source.
- **P4. `Io.evented`.** Gate: each test that waits on a descriptor returns the same result under
  `Io.threaded` and `Io.evented`. Only on Linux in this environment; other platforms are PENDING-CI.
- **P5. Removal of `spawn`/`join`/`chan` from core.** Only after P1–P4 pass. The tests in
  `rux/tests/rux/chan_*`, `showcase_conc` and `err_spawn_plain` move to `std.io`. Gate: the
  same goldens, with the new source, produce the same output.
- **v2. `Io.coroutine`.** A separate spec, after P5. It needs the Rux IR (`rux-native`) to exist
  first, because the state-machine transform is an IR pass. Pointer: the v2 spec is `doc/design/rux-io-v2.md`
  (decisions V2-1 to V2-5; V2-1 withdraws the `rux-native` prerequisite stated here).

## 9. Not in v1

- Mutex, condition, semaphore, RwLock, futex, atomics (D4).
- Fibers and green threads (D5).
- Stackless coroutines (D3, v2).
- Closures with captures as tasks. Entries are named `worker fn`.
- Batch I/O (`io.Batch` in Zig). Later, once buffer ownership in batches is specified.
- Deadlock freedom. Blocking operations can deadlock. This is documented, not checked.
- An io-level event loop inside io operations (for `Io.evented`). A v2 item; it needs stackless coroutines (D3). Section 22, D-P4.

## 10. Open questions

- Q1. Can Rux express `Future(T)` as a generic type with linear use, or must each result type have
  its own future type?
- Q2. How is a function reference lowered to a Rul `func_id`, so that `io.async(f, args)` can name
  `f`? (Carried over from rux-concurrency.md Q2.)
- Q3. Channel message order with several senders. Must be stated in Rul before std promises it
  (carried over from rux-concurrency.md Q3).
- Q4. Are the task and channel opcodes implemented on the macOS and Windows backends? Carried over
  from rux-concurrency.md Q4.
- Q5. Does `TaskJoin` return more than one `i64`? v1 assumes one value, passed through a channel
  when more are needed.
- Q6. Whether `Io.evented` is Linux-only in v1 (epoll), with kqueue and IOCP later.

## 10. Answers to the open questions (P1 state)

- Q1 (generic Future). Answered by reading: Rux has no generics (doc/design/highlevel.md). Future is
  monomorphic on i64 (D-L2). Results of other types go through a channel. Enforced: `io_async` rejects a
  function that does not return i64 (K_S589, not yet covered by a test).
- Q2 (function reference). Answered by reading and test: a function is named in the source, not passed as a
  value. `io_async(io, f, ..)` resolves `f` at compile time (`find_fn`) and lowers to a direct `Call f(..)`
  (test io_blocking). No function values exist in v1; `fntable` is indirect and is not used here. Guessed: the
  worker-fn requirement is kept under Io.blocking so that programs stay portable to Io.threaded.
- Q3 (channel order with several senders). OPEN. To be answered in P3, by a test that sends from two workers.
- Q4 (macOS and Windows backends). Answered by grep: TaskSpawn, TaskJoin and the channel opcodes appear in
  rux/asm.rux, vfy.rux, x64.rux and cli.rux only. aarch64.rux has no task opcode. macOS and Windows: no
  task lowering found. So Io.threaded is x86_64 Linux only; other targets are PENDING-CI.
- Q5 (TaskJoin result). Answered by reading: the lowering emits `TaskJoin i64x1` (one i64 lane,
  rux/rux.rux `lower_task`). v1 assumes one i64. Guessed: the spec text does not say more.
- Q6 (Io.evented Linux only). Answered in P4 by grep: the eventfd and epoll opcodes appear in asm.rux, vfy.rux, x64.rux,
  cli.rux, rux.rux and rt/sys.S only. aarch64.rux has none, and there is no macOS or Windows lowering. v1 is Linux x86_64
  only. Choosing Linux at all is a guess from the brief; the grep is the evidence for what exists.

## 11. Implementation decisions (P1)

- L1 (= D-L1, see section 17). `Io` is a tag, not a struct. Rux `record` is a layout constant, not a value (highlevel.md), so
  an `Io` is an i64 of type `Y_IO`: 0 blocking (P1), 1 threaded (P2), 2 evented (P4). Each operation will
  dispatch with `switch` on the tag from P2 on; P1 has one implementation and emits no switch.
- L2 (= D-L2). `Future` (`Y_FUT`) carries an i64 result under Io.blocking, and a task handle under Io.threaded.
- L3 (= D-L3). `Group` and `Queue` are monomorphic on i64 (P2, P3). A region goes through a channel.
- L4. Names: Rux has no method syntax (`x.f(..)`), so `io.async(f, a)` is `io_async(io, f, a)`. The builtins are
  `io_blocking`, `io_async`, `io_concurrent`, `io_status`, `io_await`, `io_cancel`. Types: `Io`, `Future`,
  `ConcFuture`. Guessed: the spec's `future.cancel(io)` is `io_cancel` with the same return value.
- L5. `io_concurrent` returns `ConcFuture` (`Y_CFUT`). That type is what the spec calls `Future(T) |
  ConcurrencyUnavailable`: Rux has no sum type, so the unavailable case is a state read with `io_status`.
  Under Io.blocking `io_status` is 1 and the value is 0; `io_concurrent` never runs `f`. Guessed: this encoding.
- L6. Io.blocking `io_await` of a ConcFuture stops the program with status 63: the lowering asks for 70 (`_ = SysExit`) and
  `sys_exit` caps the status at 63. Nothing was started, so there is no value. `cap auto` adds STDIO for it (`io_await_cap`).
- L7. Io is not linear in v1 (the spec lists it under S3). It is a capability passed to many calls, so it may be
  used many times. Future and ConcFuture are linear. S9 (no escape) is partly in place: an Io or a future cannot
  be a function result, a parameter of a future type, or a region type (K_S600 to K_S602). Channel sends of an Io
  are P2 work.
- L8. Linearity is checked by the compiler on the `let` variable (`V_LIN`, field 7 of the variable table). A future
  must be consumed (`io_await` or `io_cancel`) in the scope where it was declared, once, and only by those
  operations (`io_status` only reads it). The checks are at the end of a block (S8), at `return` (S8), and at
  `break`/`continue` that leave the loop where it was declared (S8). A consumption in a nested block is an
  error (the scope rule). This is stricter than the spec; the checks are on straight-line code only.
- L9. S2 by rejection: `io_async` and `io_concurrent` refuse a region argument (K_S590). Regions move only through
  channels. This is stricter than "moved into the task".
- L10. S1 is enforced by the existing region typestate (`G_MOVED`, `err_moved_use`). The test err_io_s1 passes on the
  original compiler too; it pins the rule for the Io layer.
- L11. Known pre-existing bug, not fixed in P1: a binary operator whose operand is a literal is printed as a
  bare number (`$t = Mul 1 100`), which asm reads as a node index. `let st = 1; st * 100` returns 63 on the
  original commit (bf26cab). Fixing it changes the goldens of existing tests, which P1 may not do. The Io tests
  avoid literal operands in arithmetic. Reported in the final report.

## 12. Status of P2 (threaded) and what is not done

Implemented: `io_threaded()` (tag 1). `io_async`, `io_concurrent`, `io_status`, `io_await` and `io_cancel`
dispatch on the tag with a value `if` (`If proof=k (io == 0)`, the blocking arm, `Else`, the threaded arm,
`End`). The threaded arm spawns with `TaskSpawn` (CAP_TASK | CAP_DIVERGE, 0x208) and joins with `TaskJoin`.
The compiler emits these; the tests run real threads (io_threaded*). Section 11 L1 is superseded: there is a
dispatch from P2 on, not one implementation.

Decisions added in P2:
- L12. `io_async` and `io_concurrent` take at most one argument in v1, under both tags (K_S607). `TaskSpawn`
  takes one argument in the existing lowering; more would need CallArg chains. Guessed limit.
- L13. Cancellation is a join in v1: `io_cancel` waits for the task and returns its result. No cancel point
  exists, because a worker cannot read a cancel flag (share-nothing: the signal would need a channel). This
  deviates from section 6 of the spec. Guessed to be acceptable for P2; not done.
- L14. S9 for channels: an Io variable cannot be sent through a channel (K_S606, checked before the arguments
  are lowered). Returning an Io or storing one in a region was already rejected in P1.
- L15. S5 is the existing rule: a worker that calls FFI is rejected (err_io_s5 reproduces err_worker_ffi through
  io_async).

Not done in P2 (the P2 gate is NOT met):
- `Group` (group.async, group.await, S4: join at scope end, regions dropped at join). No design for dynamic
  handle storage in this language yet (static regions only; a handle table needs region stores with bounds
  proofs inside the emitted dispatch). The S4 negative test is missing.
- Cooperative cancellation (cancel points, `recancel`, cancel protection, section 6).
- The gate "for every test program without I/O, output under Io.threaded equals output under Io.blocking" is
  checked on the Io test programs only (io_blocking/io_threaded, io_param/io_threaded_param,
  io_scope/io_threaded_scope: the same exit codes). The existing suite does not use Io.

Not started: P3 (Queue, Select), P4 (Io.evented), P5 (moving spawn/join/chan into std.io).

## 13. Status of P2 (complete except cancellation) and P3 (partial)

P2: `io_group`, `group_async`, `group_await` (Group, S4) are implemented. Group is linear: a group that is not
awaited before its scope ends is an error (K_S608); a group is awaited once, in the scope that made it, and holds
at most 8 tasks in v1 (K_S609). Its task operands are kept in region `r_grp` (17 cells per group: a count and 8
kind/value pairs), reset when the group is bound by let.
- L16. `group_await` returns 0; the task results are dropped in v1 (no result collection). Guessed.
- L17. Cancellation is still a join (L13). Section 6 is not implemented: no cancel point exists in v1.
- Gate: negative S2 (region argument), S4 (leak, twice, depth, limit, await through io_await), S5 (err_io_s5);
  S9 (err_io_chan). The err_group_depth diagnostic reuses the future message (K_S597): it is the same rule.

P3: S6, S7 and Select (two channels) are implemented and tested.
- S6, closed state: the runtime already does this. `ChanSend`/`ChanTrySend` on a closed channel return -32
  (EPIPE), receives drain and then return 0 (`rt/sys.S` rt_chan_send, rt_chan_recv). Tests: queue_closed_send,
  queue_closed_drain, queue_closed_empty. The status of a send is checked with `i64(d < zero)`, where `zero` comes
  from `close()` (returns 0): a literal operand in a binary expression is not lowered correctly (see L11).
- S7, capacity: parse_chan rejects a capacity outside 1..=65536 (K_S619), at the capacity token. Before this,
  `cap 0` and `cap 65537` were accepted silently. Tests: err_queue_cap0, err_queue_cap65537, queue_cap_limits.
- Select: implemented for two scalar channels, `io_select(io, c1, c2)` (L18). Tests: select_index_a/b,
  select_value, select_none, select_threaded; errors err_select_args, err_select_region, err_select_unknown.
- L18. io_select returns the index of the first ready channel (0 or 1), or -1 when none is ready. The value is
  read with `recv_val` after the call. Blocking polls once (nothing else can run, so a wait would stall); threaded
  polls until a channel is ready. Guessed: the brief puts Select in P3 and section 3 marks it v1.1; implemented as
  v1 per the brief. Select over more than two channels is not in v1.
- L19. `recv_val` is emitted with `a=0` for any channel: the verifier requires it, and the received value is kept
  per thread (CLV). Before this, `recv_val` on a channel other than the first was rejected by the verifier.
- Queue names: the existing `send`/`recv`/`close` builtins are the bounded queue. The io-parameterised names
  (`queue.put(io, v)`) are not added. Open.
- Q3 (order with several senders): not answered.

P4 (Io.evented): not started.

## 14. Status of P4 (Io.evented): partial

Implemented: `io_evented()` is tag 2 (one thread). The inline test is now `(io & 1) == 0`, so tags 0 and 2 run
`io_async` inline and tag 1 spawns. `io_concurrent` under Io.evented is unavailable, as under Io.blocking
(status 1; io_cancel gives 0). Tests: evented_feed_{evented,threaded,blocking} (same exit 9), evented_status (1).
- L20. Io.evented runs tasks inline on the one thread. A feeder that sends into a channel has already run when the
  program waits, so a select or a receive that depends on it returns the same value as under Io.threaded.
- L21. io_select under Io.evented polls once, like Io.blocking (nothing else can run on the one thread).

Not done (the P4 gate is NOT met):
- The descriptor-wait gate: a test that waits on a bound eventfd with `sys_epoll_wait` cannot run on the selfhost
  x64 backend, which rejects `SysEventfd` (opcode 0x8B) with "unsupported opcode 8b". That test was written, failed
  for this reason, and was removed; the gate needs x64 support for 0x8B (and the epoll opcodes) or another runner.
  Not passed; not weakened.
- Io.evented waits on descriptors through an event loop (epoll) inside io operations: not implemented. The
  current evented tag only changes task placement.
- Other platforms: PENDING-CI (the Io.threaded and Io.evented lowering is Linux x86_64 only).

## 15. Status after the second P3 pass

- Select over two to four scalar channels: `io_select(io, c1, ..., ck)`, index of the first ready one, -1 when none
  (L18 extended). Tests: select_index_a/b, select_three, select_value, select_none, select_threaded; errors
  err_select_args (count), err_select_region, err_select_unknown.
- Queue names of section 3: `queue_put(io, q, v)` is a send and returns its status (0, or -32 when the queue is
  closed: S6). `queue_get(io, q)` is a receive followed by recv_val and returns the value. Tests: queue_io_blocking,
  queue_io_threaded, queue_io_closed; error err_queue_args.
- L22. queue_get on a closed, empty queue stops the program (L23). The status is not returned, so a caller that
  must go on after the queue is drained uses `recv` directly and reads the value only when the status is 1.
- L23. `recv_val` returns the value of the last scalar receive of the thread. When that receive got nothing (the
  channel was empty or closed), or the thread did no receive, the program writes `rux: recv_val: no value was
  received (the channel was empty or closed)` to stderr and exits with status 77 (the `rul run --tier0`
  interpreter exits with status 2). `recv` and `try_recv` still return their status: 1 got, 0 closed, -11 empty.
  A spawned worker starts with no received value.
  Since 2026-12-28 `res_send`, `res_try_send`, `res_recv`, `res_try_recv` and `res_spawn` give the same codes as a
  `SysResult`, and `res_recv` of a region gives `Err(ENOMEM)` where `recv` traps 74 (`error-handling.md`, section 3.3).
- L24. A program that receives from a channel (`recv`, `try_recv`, `queue_get`) and has no `send`, `try_send` or
  `queue_put` for it is refused. Not checked for an `export chan` or `import chan`, or in a module compiled alone
  (`--module`). `io_select` is not a receive for this rule.
- Cancellation (section 6): still NOT implemented; io_cancel joins (L13).
- Descriptor waits (P4): passed on Linux (section 16).

## 16. P4 descriptor gate: passed on Linux (x86_64)

Done in the x64 backend and runtime:
- `SysEventfd` (0x8B): `rt_eventfd` (eventfd2, CLOEXEC, flags checked) claims a VFD entry with tag 0x34
  (kind 4 eventfd, can read, can write). `g_evf` in x64.rux calls it.
- Read and write on an eventfd go through the VFD table (`rt_fdent`), not the descriptor table. Checked: a 8-byte
  write returns 8, the read returns 8.
- `ChanBindEventfd` (0x8C): `rt_chan_bind` keeps a 16-entry table at r15+BIND (3328, 16 bytes each: channel header
  address, guest fd; the free bytes between EVB and NSC). A bind replaces an earlier bind of the same channel;
  -1 unbinds; a fd that is not an eventfd gives -22 (EINVAL), a full table -12 (ENOMEM).
- A successful scalar or region send, and `close`, call `rt_wake`, which writes 1 to each eventfd bound to the
  channel. `SysClose` of a bound eventfd removes its bindings (spec 0x8C: the bind is removed with the fd).
- `SysEpollWait` returns the ready eventfd.
- The blob (K_RTSYS) and the RTE_* offsets are written by rt/blob.py (it runs rt/mkblob.sh; `--check` compares).

Tests (rux/tests/rux): chan_bind_evented and chan_bind_threaded (both exit 10: the epoll wait returns after the
worker's send, with the same result under Io.evented and Io.threaded); chan_bind_unbound (no bind: the epoll wait
with timeout 0 returns 0, exit 9); chan_bind_notfd (negative: binding fd 0 is rejected, exit 1); evented_fd_evented
and evented_fd_threaded (epoll wait on an eventfd written by main, exit 2); chan_bind_unbound_threaded (the threaded
twin of chan_bind_unbound, exit 9, added at the P4 close-out so that every descriptor-wait test has a threaded twin).

Not done here: cooperative cancellation (section 6, P2). Still a join (L13).

## 17. Close-out of P4; decisions D-L1 to D-L3; status of P2 to P5

Decisions (final, from the brief). Each is recorded with what the code does.

- D-L1. `Io` is a struct holding an enum tag (blocking, threaded, evented). Each operation dispatches on the tag. No
  function pointers in v1. Implemented differently in wording only: `struct` is a record layout, not a value
  (highlevel.md:218), so a struct value holding a tag cannot be written. `Io` is an i64 of type `Y_IO` holding the enum
  tag (0 blocking, 1 threaded, 2 evented). The dispatch is a value `if` on the tag (section 12), not a `switch`. The
  capability is the same; only the representation differs. The brief should be read with this difference.
- D-L2. `Future` carries an i64 result only. Implemented as L2 (section 11).
- D-L3. `Group` and `Queue` are monomorphic on i64. A region goes through a channel, as in chan_region. Implemented as L3,
  section 13, and section 15.

Status by phase (2026-12-21, commit of this section):

- P1 (Io and Io.blocking): met, as in section 11.
- P2 (Io.threaded, Group, Future): NOT met. Cooperative cancellation (section 6) is not implemented: `io_cancel` joins
  (L13, L17). The S9 negative test for channels exists (err_io_chan), but the cancel points and recancel do not. Group
  is implemented (section 13).
- P3 (Queue and Select): NOT met. Q3 (channel order with several senders) is still open, and the spec says it is answered
  in P3. Select covers channel sources only (two to four channels); the gate says "each source", and channels are the only
  source type in v1.
- P4 (Io.evented, Linux only): gate met as written. Every descriptor-wait test has a threaded twin with the same result
  (section 16, plus chan_bind_unbound_threaded). Open inside P4: there is no event loop inside the io operations. Io.evented
  places tasks on one thread (L20), and its descriptor waits are explicit `sys_epoll_wait` calls, the same under both tags.
  The brief's "event loop on epoll" is therefore not built as an io-level loop. Recorded here and in the report; not
  guessed to pass. Other platforms: PENDING-CI (no epoll or eventfd lowering exists on aarch64, macOS or Windows; Q6).
- P5 (move spawn, join, chan to std.io): NOT STARTED. The brief allows P5 only when P1 to P4 all pass. P2 and P3 do not
  pass, so the core is unchanged: `spawn`, `join` and `chan` behave as before this section.

Gates at the P4 close-out (real counts from one full run of rux/bootstrap.sh and the eight gate commands, on the
tree that includes chan_bind_unbound_threaded):

- `sh rux/bootstrap.sh`: stage 2 == stage 3 (asm 391009, vfy 502901, x64 309870 bytes).
- `check_rux`: pass=175 fail=0.
- `check_vfy`: corpus 217 same, 0 different; mutants 684 same, 0 different.
- `check_x64`: 291 same, 0 different (fixpoint ok).
- `check_cli`: 115 same, 0 different.
- `check_summary`: 1219 same, 0 different (5 unsupported).
- `tier0/check_tier0.sh`: 30 same, 0 different.
- `tier0/check_tier0_f64.sh`: 20 same, 0 different.
- `check_bench`: 83 same, 0 different (11 unsupported).

Pre-existing, not changed here: `check_summary` prints "cannot open" for rux/tests/wp-tools/inspect_small.rul and
rux/tier0/tier0.rul (exit 0; the count is still 0 different).

Open items, in order: (1) cooperative cancellation, S9 and the section 6 negative tests (P2); (2) Q3 by a test with two
senders, and the Select sources (P3); (3) an io-level event loop for Io.evented if the brief means more than the explicit
epoll calls (P4); (4) P5, only after (1) to (3).

## 18. D-L4 (cancellation ABI) found infeasible as written; Q3 answered; status after this pass

D-L4 (from the lead's brief): option (a). Each future gets a hidden second i64 parameter, a cancel token that is a channel
handle, and `io_cancelled()` in the worker is a try-receive on that token. Checked against the code before any change:

- A channel operand is a compile-time slot. `x64.rux` `g_chan` reads the slot as an immediate (`slot = cg::na(i)`), and
  `chan_decl(slot)` / `chan_off(slot)` are looked up at compile time. A `ChanTryRecv` therefore cannot name a channel
  that the worker learns at run time from its argument.
- The verifier requires a `chan_decl` proof for each slot before a channel op (vfy.rux K_S694), and `rux.rux` allows at
  most 16 channels in a program (K_S180), counting the user's own.
- The two-argument spawn is available: `TaskSpawn` takes `CallArg` for arg1 (vfy.rux K_S245, K_S247, K_S248), so the
  hidden parameter could be passed. The obstacle is the receive, not the spawn.

Consequence: the worker cannot find its own token channel. The two workable forms all change more than this phase:
- (i) one static cancel channel per `io_async` site, the worker cloned per site so that each clone reads its own slot:
  at most 16 channels in total, and two live futures from one site (a loop body) would share one slot.
- (ii) a new opcode pair (`TaskCancel` by the handle, `TaskCancelled` read by the worker) backed by a flag in the task
  metadata of rt/sys.S. This adds opcodes to the spec, asm, vfy, x64 and the runtime blob. doc/rul_spec_v1.md line 342
  says an incompatible ISA change needs a new RL_MAGIC; adding opcodes must be checked against that rule.
- (iii) keep cancellation as a join (L13, L17). Section 6 is then not implemented, and P2 is not met.

Decision needed from the lead. Not chosen here, because (ii) changes the VM and (i) is limited in a way the brief did not
foresee. Until a choice is made: `io_cancel` still joins, and the section 6 negative tests are not written.

Q3 (channel order with several senders): answered by test. `chan_order_threaded` and `chan_order_blocking` (exit 33)
send ascending runs from two workers on one channel and check that each sender's values stay in order. The threaded
variant gave 33 in 200 of 200 runs. This shows per-sender order in the tests, not a proof; the order across senders is
not promised.

Status by phase after this pass:
- P1: met (section 11).
- P2: NOT met. Cancellation blocked (above). Group, S2, S4, S5, S8, S9 for channels and the threaded/blocking twins hold
  as in section 13. The P2 gate needs cancellation.
- P3: Q3 answered. S6 and S7 met (section 13). Select over channels: `io_select` covers two to four scalar channels.
  Region channels are not selectable: err_select_region (a region cannot leave a select without a move, which the
  select builtin does not have). The brief's "each source" is read as "each source kind v1 has": scalar channels. Guessed.
  Queue operations: queue_put, queue_get (section 15). P3 gate: met on that reading.
- P4: gate met as written (section 16). An io-level event loop is NOT built. The gate does not need it: each descriptor
  wait is an explicit epoll call and has a threaded twin with the same result. The brief's phrase "event loop on epoll"
  is read as the descriptor-wait mechanism, not a loop inside io operations. Guessed; the lead may ask for the loop.
- P5: NOT started. It requires P1 to P4 to pass, and P2 does not.

## 19. D-L5: cancellation by a hidden cancel channel (lead decision, final); status of this pass

D-L5 (lead, final): the compiler declares one channel per call site of io_async and io_concurrent, using the existing
channel declaration. The worker reads its cancel signal with ChanTryRecv on that channel. io_cancel sends on it before
joining. The 16-channel limit stays; exceeding it is a compile error. The cancel channel carries only i64 and no region.
No opcode is added and the ISA is unchanged. Io.threaded was concurrent but not parallel on the x86_64 backend (sections
4 and 7) at the P2 pass; D-P1 (section 23) makes it parallel there.

What the code does (decisions made in P2 to fit D-L5 to section 18; each is a guess, listed in the report):

- D-L5a. One hidden channel per worker fn, not per call site. A ChanTryRecv names a compile-time slot (section 18), so
  one worker body cannot read two channels, and cloning the worker per site is a larger change. Therefore a worker that
  reads cancellation (its body uses io_cancelled, io_recancel, io_protect or io_unprotect) may be the function of at most
  one io_async or io_concurrent site in the program. A second site is a compile error (K_S633). Under this rule each
  live future of such a worker has its own channel, as D-L5 intends. A worker that does not read cancellation has no
  channel and may be used at any number of sites.
- D-L5b. io_cancel sends the cancel token only when the worker reads cancellation. Otherwise it joins, as in L13. So
  programs that do not use cancellation compile to the same code as before (no golden changes).
- D-L5c. The cancel point is io_cancelled() only. It is a non-blocking receive of the token: 1 when a token was consumed,
  else 0. A blocking recv or send is not a cancel point in v1 (section 6 says any io operation that can wait; v1 has no
  cancellable wait, so this is narrower).
- D-L5d. io_recancel() sends the token again (section 6, recancel). It is a non-blocking send.
- D-L5e. Cancel protection is io_protect() and io_unprotect() in the worker, a lexical region (section 6, blocked and
  unblocked). Inside it io_cancelled() is the constant 0 and the token stays pending. Protect and unprotect must balance
  within one block; a return inside a protected region is an error (K_S636, K_S635, K_S634). The names are a guess.
- D-L5f. io_cancel returns the worker's own i64 result, as in L13. There is no Canceled value: Rux has no sum type, so a
  cancelled worker reports through its return value. Guessed.
- D-L5g. The cancellation builtins are valid only in a worker fn (K_S632) and take no argument (K_S202).
- D-L5h. Before each spawn of a worker with a cancel channel, the channel is drained (a non-blocking receive, cancel_drain).
  A loop reuses one io_async site, so a token left by an earlier instance (an unpolled io_cancel, or an io_recancel) must
  not reach the next instance. Test cancel_loop_threaded: exit 7; without the drain it is 9.
- D-L5i. A worker that reads cancellation may be started only by io_async or io_concurrent, once per site. group_async
  (K_S638) and plain spawn (K_S639) of such a worker are errors: a group holds its tasks until group_await, so a loop
  would start several live instances on one channel.

Tests (rux/tests/rux): cancel_threaded (exit 11: the worker polls until the token arrives); cancel_recancel_threaded
(exit 11: one token is consumed, recancel restores it, a second is consumed, the third check finds none);
cancel_protect_threaded (exit 5: no token is seen inside the protected region, one is seen after it); cancel_none_threaded
and cancel_none_blocking (exit 7 under both tags: no cancel, so the result is the same under Io.threaded and Io.blocking);
cancel_blocking (exit 7: io_cancel under Io.blocking, the worker ran inline before the cancel), cancel_recancel_blocking
(exit 11), cancel_name_clash_threaded (exit 7: a user channel named like the worker; the hidden channel is not found by
name), cancel_loop_threaded (exit 7: D-L5h).
Negative: err_io_cancelled_main, err_io_recancel_main, err_io_protect_main (K_S632), err_io_cancelled_args (K_S202),
err_io_cancel_shared (K_S633), err_io_protect_return (K_S636), err_io_protect_block (K_S635), err_io_unprotect_none
(K_S634), err_io_cancel_limit (K_S180: 16 channels plus a cancellable worker), err_io_cancel_group (K_S638),
err_io_cancel_spawn (K_S639).

Timing margin: the threaded cancel tests poll up to 1000000 times (vfy bound limit) for the token. The token is sent
before the join, so the poll finds it unless the main thread is descheduled for longer than the poll loop runs. This is
a margin, not a proof; it is stated in the report.

Status of the red-first order: the 14 tests of the first commit (963382a) failed on fbb4d02 (unknown function io_cancelled,
and the loop-bound limit of 1000000 found in the first run). Before the fix, one message was reworded: the block rule (K_S635)
says "io_protect and io_unprotect must pair within one block", not "io_protect is not ended in the block where it began",
because an io_unprotect that closes a protect begun outside the block breaks the same rule. err_io_protect_block was updated
to the new text in the commit of the fix. After the fix, the tests cancel_blocking, cancel_recancel_blocking,
cancel_name_clash_threaded, cancel_loop_threaded and err_io_cancel_group, err_io_cancel_spawn were added; they were not written
red first, and the report says so. The loop test failed red with exit 9 (the stale token), and the drain fixed it.
Goldens: the .rul and .rl goldens of the cancel tests were re-blessed once, because the drain adds one line
(`_ = ChanTryRecv i64x1 a=S b=0`) before each spawn; the exit codes did not change. The goldens of programs that name no
cancellation builtin did not change (no existing test has a golden change).

## 20. Status by phase after the P2 pass (2026-12-21)

- P1 (Io and Io.blocking): met (section 11).
- P2 (Io.threaded, Group, Future, cancellation): met on the stated gate. Cancellation is implemented as D-L5 (section 19).
  Gate items: (a) output of the Io programs under Io.threaded equals Io.blocking, checked on the pairs io_blocking/io_threaded,
  io_param/io_threaded_param, io_scope/io_threaded_scope, cancel_none_blocking/cancel_none_threaded and the pair
  chan_order_blocking/chan_order_threaded. Read as "every program that uses Io": a program with no Io has no tag to vary.
  (b) negative tests for S2, S4, S5, S8, S9 are in section 13 and for section 6 in section 19. (c) CAP_TASK = 0x200 was
  confirmed in section 7 (doc/rul_spec_v1.md line 62, rux/vfy.rux).
- P3 (Queue and Select): met on the reading in section 18 (Select over scalar channels; the only source kind in v1).
- P4 (Io.evented, Linux only): met as written (section 16). The io-level event loop is NOT built, and it cannot be in v1
  by the decisions: an Io.evented task runs to completion inline (L20), so an io operation has no suspended task to
  resume; resuming needs stackless coroutines (D3, v2) or fibers (D5, excluded). The descriptor-wait gate needs only the
  explicit epoll calls, which pass. Other platforms: PENDING-CI.
- P5 (move spawn, join, chan to std.io): NOT DONE. The brief allows it once P1 to P4 pass, so it is now in scope, and it
  is blocked by a missing language feature: Rux has no `use` or std module (rux-open-questions.md item 25, `use stdlib::X`
  is not a Rux keyword; the only prepend form is the generated interface text of the removed converter `rul2rux`). Moving the builtins also
  needs a compiler gate (lower_task and lower_chan refuse without the import), and the moved tests (13 files: chan_* (11),
  showcase_conc, err_spawn_plain) would have an added import line, which shifts the line numbers in their goldens
  (`# NAME.rux:LINE`). That is a change of expected output, so the brief says to stop. A decision is needed from the lead:
  the form of the import, and whether golden line numbers may change.

Gates at the end of this pass: see the report that accompanies commit history; counts are in section 21.

## 21. Gate counts at the end of the P2 pass

Real counts from one full run of the gate set (rux/bootstrap.sh and the gate commands), on the tree of commit 4bfd8a4
(the spec commit after it does not change code). Baseline on fbb4d02, the same commands before any change:

| Gate | fbb4d02 (baseline) | now |
|---|---|---|
| `sh rux/bootstrap.sh` | stage 2 == stage 3; asm 391009, vfy 502901, x64 309870 | same |
| `check_rux` | pass=177 fail=0 | pass=197 fail=0 |
| `check_vfy` corpus | 217 same, 0 different | same |
| `check_vfy` mutants | 684 same, 0 different | same |
| `check_x64` | 291 same, 0 different | same |
| `check_cli` | 115 same, 0 different (15 unsupported) | same |
| `check_summary` | 1219 same, 0 different (5 unsupported) | same |
| `tier0/check_tier0.sh` | 30 same, 0 different | same |
| `tier0/check_tier0_f64.sh` | 20 same, 0 different | same |
| `check_bench` | 83 same, 0 different (11 unsupported) | same |
| `check_rux_coverage` | (not in the brief's list) | rows=137 fail=0 |

The 20 new rux tests are the 14 of the red commit, the 4 added after the fix (cancel_blocking, cancel_recancel_blocking,
cancel_name_clash_threaded, cancel_loop_threaded) and 2 error tests (err_io_cancel_group, err_io_cancel_spawn): 177 + 20 = 197.
The threaded cancel tests were run 15 times: 15 of 15 passed (6 tests per run).

The check_summary lines "cannot open" for rux/tests/wp-tools/inspect_small.rul, rux/tier0/tier0.rul and
rux/archive/x64-parts/0_head.rul are the same as on the baseline; they are not new.

Not checked by any gate: the 5000-line limit of the brief. rux/rux.rux was 10368 lines before this pass and is 10660 lines after it; the limit was already
exceeded and splitting the compiler is outside this pass.

## 22. Close of the I/O plan: decisions D-P5, D-P4, D-P2

Lead decisions, final. Each one says what the code does and why. This close changes no code, no ISA and no golden.

- D-P5. P5 (move `spawn`, `join` and `chan` from core to `std.io`) is DEFERRED and is not built. The brief allows P5
  only when P1 to P4 all pass, and P4 is met on its written gate only (D-P4). The code is unchanged: `spawn`, `join`,
  `chan` and `worker fn` stay in core, as the low-level `std.task` layer of section 2. Blockers, from section 20: Rux has
  no `std.io` import form (rux-open-questions.md item 25), and moving the builtins needs a compiler gate
  (`lower_task`, `lower_chan`). The 13 moved tests would also get an import line, which shifts the `# NAME.rux:LINE`
  lines in their goldens. The golden change is the reason to defer, not a fix for it.
- D-P4. `Io.evented` waits on descriptors are explicit `SysEpollWait` calls (`sys_epoll_wait`). The same calls are made
  under both tags, so the wait does not depend on the tag. The tag changes only where a task runs (section 14, L20).
  Evidence: chan_bind_evented and chan_bind_threaded both exit 10; evented_fd_evented and evented_fd_threaded both exit 2.
  No io operation runs an event loop. That is out of scope for v1 and is a v2 item (section 9). Resuming a suspended io
  operation needs stackless coroutines (D3, v2) or fibers (D5, excluded). So P4 is met on the written gate of
  section 16, and the loop gap is stated here, not counted as met.
- D-P2. Cancellation is D-L5 as the code has it (section 19). The hidden cancel channel is one per worker fn, not one per
  call site as the lead's wording had it: a `ChanTryRecv` names one compile-time slot, so one worker body cannot read two
  channels. Per-site channels would need a clone of the worker per site, which is a larger change not made here. So a
  worker that reads cancellation may be the function of at most one `io_async` or `io_concurrent` site (K_S633). The
  16-channel limit is kept (K_S180). No opcode is added.
  Cancel protection and the rest of section 6, exactly as the tests show it:
  - Cancel points: only `io_cancelled()`, a non-blocking receive (D-L5c). A blocking receive or send is not a cancel
    point. So section 6's "any io operation that can wait" is NOT met.
  - Protection (section 6, blocked and unblocked): `io_protect()` and `io_unprotect()` are a lexical region. The test
    cancel_protect_threaded (exit 5) shows no token inside the region and one after it. Errors: err_io_protect_return
    (K_S636), err_io_protect_block (K_S635), err_io_unprotect_none (K_S634). No test covers protection under Io.blocking.
  - Recancel (section 6): `io_recancel()` is a non-blocking send (D-L5d). Tests cancel_recancel_threaded (exit 11) and
    cancel_recancel_blocking (exit 11).
  - No `Canceled` value (D-L5f). A cancelled worker reports through its return value.
  - Timing: the threaded cancel tests poll up to 1000000 times. This is a margin, not a proof.
  Status against section 6: cancel points are narrower than the section says, protection is implemented under
  Io.threaded only, and recancel is implemented. The section 6 cancel-point rule is not met for blocking operations.
- Threading claim: Io.threaded is concurrent and parallel on x86_64 Linux (section 23).

Gates at the close (run on the tree at this commit's parent, 3efda92, with no code change):
- `sh rux/bootstrap.sh`: exit 0; "bootstrap: ok, asm 391009 bytes, vfy 502901 bytes, x64 309870 bytes, stage 2 == stage 3".
- `sh rux/check_rux.sh`: exit 0; "rux tests: pass=197 fail=0". Same as section 21.
- No golden was changed.

## 23. D-P1: tasks are OS threads on x86_64 Linux (parallel Io.threaded)

Lead brief, item by item. The decision is D-P1. The ISA, the verifier and the opcode operands are unchanged. The
change is in the x86_64 runtime (rux/rt/sys.S, sections "channels and tasks" and "tasks (OS threads)") and in
three exit sites of rux/x64.rux.

What the code does:

- D-P1a. TaskSpawn (`rt_task_spawn`) claims a slot of the task table under the lock, maps a runtime block (a copy of
  the spawner's block, with fresh buffers for every declared region and depth and stack budget zero) and an 8 MiB
  stack (its lowest page is a guard), and calls clone with CLONE_VM, CLONE_FS, CLONE_FILES, CLONE_SIGHAND,
  CLONE_THREAD, CLONE_SYSVSEM, CLONE_PARENT_SETTID and CLONE_CHILD_CLEARTID. The child starts on its own stack with
  its block in r15 and calls the worker. Its result goes to its slot, and then the slot is marked done under the lock.
- D-P1b. TaskJoin (`rt_task_join`) waits until the slot is done (rt_wait), then until the kernel clears the thread id
  (CLONE_CHILD_CLEARTID, so the thread has finished with its stack). Then it unmaps the stack, the buffers of the
  declared regions (the un-dropped regions are reclaimed here) and the block, and it frees the slot with gen + 1.
  The handle rules are unchanged: -3 (ESRCH) for a stale handle, -35 (EDEADLK) for a self join.
- D-P1c. The shared state is the channel block (r15 + CHB), the virtual fd table (r15 + VFD) and the task table
  (r15 + TASKS). Each is a pointer copied into every block. Everything else in a block is written only by its own
  thread: the regions, the depth and stack budget, the event buffer, the path and stat scratch, the arguments. The
  constant base (CDBASE) is read-only.
- D-P1d. Every channel operation runs under the task table lock (rt_lock, a futex mutex) when the program has tasks.
  A program with no task never takes it (TASKS is 0), so its code path is the same as before, apart from the stat fix.
- D-P1e. A blocking operation that cannot proceed calls rt_wait: it records the progress word, counts itself in nwait,
  releases the lock and sleeps (FUTEX_WAIT on the word). Every operation that changes state calls rt_progress: it
  advances the word, clears nwait and wakes the sleepers. A non-blocking operation that fails (EAGAIN) calls
  sched_yield, so polling loops let the other threads run. FUTEX_WAIT may return while the word has not moved; rt_wait
  then sleeps again, so that a thread is counted in nwait once (chore U2).
- D-P1f. Deadlock: when rt_wait finds nwait + 1 == live (every live thread is waiting, this one included), the process
  exits with 75. Before, this was after 4 million unsuccessful waits; now it is at once. Without tasks the result is
  the same.
- D-P1g. The program ends with exit_group (231), not exit (60), at the end of main, at SysExit and in the trap routine.
  With exit a thread would end alone and the process would stay alive while a worker runs. Single-thread programs
  behave the same.
- D-P1h. A stat between channel operations was a memory-safety bug in the coroutine runtime too: the struct stat was
  written at STB = 2368, which overlapped the channel base (2400) and TASKS (2424). It segfaulted (test
  chan_stat_clobber). STB is now at 2112, the free gap of the runtime block. The routine offsets do not change.
- D-P1i. TaskSpawn no longer runs the worker to its first wait (the coroutine model's eager start). The spawner
  continues while the worker runs. The output order of concurrent prints is not fixed by the runtime, which is what
  the Rust threads do too; the tests therefore print only after joining.

- D-P1j. The limit is 64 live tasks. A `spawn` past it returns the handle -11 (EAGAIN). Under Io.threaded, `io_async`
  and `io_concurrent` do not then run `f` inline: `f` does not run, and `io_await` returns -3 (ESRCH, the join of an
  invalid handle), a value a worker can also return. `io_status` still reads 0 for such a `ConcFuture`.

Why the shared accesses are race free (the reasoning this section asks for; the verifier is unchanged, so this is the
runtime's part):

1. Share-nothing: a region buffer, a block, a stack and a scalar cell are reachable only through the block of their
   thread. A region moves through a channel by copying its bytes into the ring under the lock (rt_chan_send_r), and
   the sender's length cell is set to 0 in the sender's own block. No pointer to a region leaves its thread.
2. Channel ring and task table: all reads and writes of a ring slot, a head, a count, a closed flag, a slot state, a
   result and a counter happen with the table lock held. The lock is a futex mutex. lock cmpxchg and xchg are full
   barriers on x86_64 (TSO), so the next holder sees what the last holder wrote. A worker writes its result before it
   takes the lock, and a joiner reads it after it has seen the slot done under the lock.
3. Lost wake-up: a waiter reads the progress word under the lock, counts itself in nwait and releases the lock, and
   then FUTEX_WAIT with that value. A change of the word between the two returns at once. Every change of the word is
   made under the lock and followed by a wake when nwait was not 0. A waiter counted in nwait is asleep on the current
   word, or about to be, and the wake covers it.
4. Deadlock exit: a thread is counted in nwait only while it sleeps on the current word, and progress resets the
   count. So when nwait + 1 == live, every live thread is counted, that is, asleep on the same word, and none can make
   progress. A thread in a system call (a blocking read or epoll_wait) is live but not counted, so the process is not
   reported as deadlocked; it waits, as a Rust thread would.
5. Lifetime: the stack and the block are unmapped only after the kernel cleared the thread id, that is, after the
   thread's last instruction. The slot is freed only after that unmap, under the lock, and its gen then advances, so
   a stale handle is refused.
6. The virtual fd table was already claimed with lock cmpxchg (rt_valloc). Its entries are written by their owner,
   and the free of an entry is a single store.

What is not verified:

- No formal proof and no model checking. The argument above is by hand. What supports it is the tests: the gates
  listed below, and the stress and parallel tests run 100 out of 100 times.
- The AArch64 backend is not changed and is not covered. Its memory-order rules (acquire-release on the rings and on
  the handoff) are still to be done; this decision is about x86_64 Linux only.
- The clone-failure path (EAGAIN from the kernel), the guard page and the 64-live limit under memory pressure are not
  exercised by any test. The futex progress word wraps at 2^32; a wrap is harmless because the wait compares the exact
  value, but it has not been run through a wrap.
- A blocking system call in a worker that waits for the main thread (or the reverse) is not reported as a deadlock.
- The eventfd bindings (BIND) are per block, as before: a bind made by one task is not seen by the others.
- Timing: the parallel test (task_flag_spin) passes under both models, so it does not show parallelism. The
  parallelism is shown by task_block_read, which hangs under the coroutines.

Tests (rux/tests/rux): task_block_read (exit 8; hangs under coroutines, exit 124 under timeout 20), task_flag_spin
(exit 41: the two workers exchange a flag through two channels; it passes under both models), task_stress_spawn (1500
spawn and join cycles, output "spawn ok"), task_stress_chan (10000 messages from two producers through an 8-slot
channel, the sum checked, output "chan ok"), chan_stat_clobber (exit 15; segfault before D-P1h). check_rux.sh now puts
timeout 20 on the program runs of the .out cases, so a hung program fails the gate instead of stalling it.

Observed, not changed: sys_exit codes are clamped to 0..63 on the x86_64 backend (g_exit). A value above 63 exits with
63 and a negative value exits with 0. The tests keep their codes within 0..63.

Gates after D-P1 (real counts, one run on the tree of this commit; baseline on 9cc56b0 is in the same order):
`sh rux/bootstrap.sh`: stage 2 == stage 3; asm 391009, vfy 506997, x64 310278 bytes (the blob grew by 408 bytes;
vfy by one page). `check_rux`: pass=202 fail=0 (197 before, plus the 5 task and channel tests). `check_vfy`: corpus 217
same, 0 different; mutants 684 same, 0 different. `check_x64`: fixpoint ok (310278 bytes); 291 same, 0 different.
`check_cli`: 115 same, 0 different (15 unsupported). `check_summary`: 1219 same, 0 different (5 unsupported).
`tier0/check_tier0.sh`: 30 same, 0 different. `tier0/check_tier0_f64.sh`: 20 same, 0 different. `check_bench`:
83 same, 0 different (11 unsupported). `check_rux_coverage`: rows=137 fail=0. `check_m8` (not in the gate): 26 same,
0 different.

Repeated runs: task_block_read, task_flag_spin, task_stress_spawn, task_stress_chan and chan_stat_clobber, each 100 runs,
100 of 100 passed on the stdout and the exit code. Extra probes, not committed: 200 runs of three workers and two
consumers on a capacity-1 channel (exact total, 200 of 200); 50 runs with 64 workers blocked at once on a channel
(50 of 50); 400 concurrent region fills checked against the expected sums; the deadlock probes exit 75 in about 3 ms.


## Inline tasks do not share regions (attack run fix)

The blocking and evented arm of `io_async` and `group_async` calls the worker on the caller's thread. Rux marks that
call with `fg=15`, and the x86_64 backend gives the call fresh, empty buffers for every declared region (the same
starting state as a spawned task) and restores the caller's regions after it returns. Without this the worker read,
wrote and freed the caller's regions, against D4 and S1.

A call that receives a coroutine handle is not marked, because the coroutine state lives in regions that move with
the handle (V2-2). The footprint of such a worker is therefore only the regions the compiler declares plus the slots
of its `effects(...)` clause. A declared region is the caller's buffer, not a fresh one. `rux` refuses a direct use of
an undeclared region; `vfy` refuses an indirect one (a helper or a `coro_resume` whose footprint holds the region), so
a worker that resumes a coroutine must declare every region in the footprint of that coroutine. `vfy` does not know
about handles: it only checks the footprint that `rux` writes.
