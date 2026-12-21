# Rux I/O and concurrency: spec v0

Status: draft for review. Supersedes selfhost/design/rux-concurrency.md (branch rux-concurrency-spec,
not merged). No code is written against this spec yet.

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
| `Io.threaded` | Real threads. `concurrent` is parallel. `async` may run inline when no thread is free. Bounded by `cpu_count`. | `TaskSpawn` 0x8D, `TaskJoin` 0x8E | P2 |
| `Io.evented` | One thread, event loop. Waits on file descriptors and channels. | epoll 0x79–0x84, `ChanBindEventfd` 0x8C | P4 |
| `Io.coroutine` (v2) | Stackless tasks compiled to state machines, run on `Io.evented` | Compiler transform | v2 |

`Io.blocking` is the test implementation. A program with no I/O must produce the same output under
`Io.blocking` and `Io.threaded`.

## 5. Safety rules

These hold for every accepted program. Each has a negative test.

- S1. A region is owned by one task at a time (Rul typestate `Owned`/`Leased`/`Moved`).
- S2. A region passed to `group.async`, `io.concurrent` or a channel send is `Moved` in the caller.
- S3. `Future`, `Group`, `Queue`, `Io` handles are linear: consumed exactly once.
- S4. A group's tasks all finish before the group's scope ends. Un-dropped regions are dropped at
  join. Results come back as values, never as shared references.
- S5. `FfiCall` is forbidden inside a `worker fn` (Rul rule).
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

`CAP_TASK = 0x200` is derived from `CAP_TASK | CAP_DIVERGE = 0x208` and `CAP_DIVERGE = 0x08`.
It must be confirmed against the Rul spec before P2.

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
  `selfhost/tests/rux/chan_*`, `showcase_conc` and `err_spawn_plain` move to `std.io`. Gate: the
  same goldens, with the new source, produce the same output.
- **v2. `Io.coroutine`.** A separate spec, after P5. It needs the Rux IR (`rux-native`) to exist
  first, because the state-machine transform is an IR pass.

## 9. Not in v1

- Mutex, condition, semaphore, RwLock, futex, atomics (D4).
- Fibers and green threads (D5).
- Stackless coroutines (D3, v2).
- Closures with captures as tasks. Entries are named `worker fn`.
- Batch I/O (`io.Batch` in Zig). Later, once buffer ownership in batches is specified.
- Deadlock freedom. Blocking operations can deadlock. This is documented, not checked.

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
