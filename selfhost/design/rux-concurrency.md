# Rux concurrency: spec v0 (share-nothing tasks and channels)

Status: draft for review. No code is written against this spec yet.

## 1. Goals and non-goals

Goals:
- Concurrency is a library, not core syntax. The Rux grammar gains no keyword for threads,
  channels, locks or async. Zig is the model: `std` provides threads and channels, the language
  provides memory safety.
- Memory safety comes from the Rul verifier, not from a second checker in Rux. Every concurrency
  operation lowers to a Rul opcode, and the verifier checks region ownership on it.
- The model is share-nothing. A value crosses a task boundary by move (for a region) or by copy
  (for a scalar). No memory is writable from two tasks at once.

Non-goals for v0:
- Shared mutable memory, `Mutex`, atomics, fences (needs new Rul opcodes; see section 9).
- Closures that capture variables. A task entry is a named function.
- Green threads, async/await, work stealing, thread pools, cancellation, `select` over channels.
- A proof that a program is free of deadlock. Blocking operations can deadlock; this is documented,
  not checked.

## 2. Model

A **task** is one OS thread (Rul `TaskSpawn`, 1:1). A task runs one entry function and returns one
scalar result when joined. Tasks never share a region.

Ownership rules (all enforced by Rul):
1. A region passed to a task is moved: the caller may not read, write or drop it after the spawn.
2. A task that is joined with regions still owned by it has those regions dropped at join
   (`TaskJoin` reclaims un-dropped worker regions).
3. A region sent on a channel is moved; the receiver owns it after `recv`.
4. Scalars (`I64` and the other scalar types) are copied.

Consequence: a value of a type that contains a region is sendable exactly when the region is moved.
There is no `Send`/`Sync` marker in v0; the verifier is the only check.

## 3. Surface (library, `std/task` and `std/chan`)

The names are provisional. The library is written in Rux and calls intrinsics only.

```
// std/task
fn spawn(entry: fn(args) -> i64, args: Args) -> Handle   // at most 4 i64 args plus up to N moved regions
fn join(h: Handle) -> i64                                  // consumes the handle
fn self_handle() -> Handle                                 // 0 on main
fn cpu_count() -> i64                                      // >= 1

// std/chan
fn channel(capacity: i64) -> (Sender, Receiver)            // capacity 1..=65536
fn send(s: Sender, value: Owned<Region> | i64) -> Result   // blocking
fn try_send(s: Sender, value) -> Result                    // returns Full or Closed
fn recv(r: Receiver) -> Result<Owned<Region> | i64>        // blocking; Closed when drained
fn try_recv(r: Receiver) -> Result                        // returns Empty or Closed
fn close(s: Sender)                                        // idempotent, wakes all waiters
```

A `Handle` and a `Sender`/`Receiver` are linear: each is consumed exactly once (`join`, `close`, or
being dropped at end of scope, which closes it). Reuse after consume is a compile error.

The exact `Args` form and the function-value form of `entry` depend on how Rux lowers a function
reference to a Rul `func_id` (see open question Q2).

## 4. Intrinsics

These are entries in the `sys_*` name table in `selfhost/rux.rux` (cf. `sys_write` → `SysWrite`).
Only the names are new; the mapping is a table, not new grammar.

| Intrinsic | Rul opcode | Capability required |
|---|---|---|
| `sys_spawn` | `TaskSpawn` 0x8D | `CAP_TASK \| CAP_DIVERGE` (0x208) |
| `sys_join` | `TaskJoin` 0x8E | `CAP_TASK \| CAP_DIVERGE` (0x208) |
| `sys_self` | `TaskSelf` 0x8F | `CAP_TASK` (0x200) |
| `sys_cpu_count` | `SysCpuCount` 0x90 | `CAP_TASK` (0x200) |
| `sys_chan_send` | `ChanSend` 0x85 | `CAP_TASK \| CAP_DIVERGE` (0x208) |
| `sys_chan_try_send` | `ChanTrySend` 0x86 | `CAP_TASK` (0x200) |
| `sys_chan_recv` | `ChanRecv` 0x87 | `CAP_TASK \| CAP_DIVERGE` (0x208) |
| `sys_chan_try_recv` | `ChanTryRecv` 0x88 | `CAP_TASK` (0x200) |
| `sys_chan_close` | `ChanClose` 0x8A | `CAP_TASK` (0x200) |

`ChanRecvVal` (0x89, reads a thread-private last scalar) is not exposed: the library returns the
received value directly from `try_recv`/`recv`. `ChanBindEventfd` (0x8C) is out of scope (it needs
`CAP_NET`).

Capabilities: a program must declare `CAP_TASK` and `CAP_DIVERGE` to use these. A function that
does not declare them cannot call `spawn`, `join` or channel operations; the verifier rejects it.

## 5. Safety rules

These must hold for every accepted program. Each rule needs a negative test (section 8).

- **S1 No aliasing across tasks.** A region is owned by one task at a time (Rul typestate
  `Owned`/`Leased`/`Moved`, 64 slots).
- **S2 Move on send and spawn.** A region passed to `spawn` or `send` is `Moved` in the caller.
- **S3 Handles are linear.** `Handle`, `Sender`, `Receiver` cannot be used after consume.
- **S4 Join reclaims.** A joined task's un-dropped regions are dropped; they are not returned to
  the caller unless sent back through a channel first.
- **S5 No FFI inside a task.** `FfiCall` is statically forbidden in `TaskSpawn` workers (Rul rule).
- **S6 Channel close.** Sending on a closed channel returns `Closed`; receiving drains the buffer
  and then returns `Closed`.
- **S7 Bounded capacity.** `capacity` is `1..=65536`; zero or larger is a compile-time or runtime
  error from the library, not undefined behaviour.

## 6. Error model

Blocking operations return values, not exceptions. `Result` carries `Closed`, `Full`, `Empty` as
variants. The library never aborts on channel state; only a verifier error stops compilation.

## 7. Platforms

The Rul opcodes are defined for x86_64 and AArch64 (Linux). macOS and Windows backends must
implement `TaskSpawn`/`TaskJoin` and the channel opcodes before the library is usable there.
This is open question Q4.

## 8. Test plan (test small data first; each rule has a test)

Negative tests (must be rejected by the verifier, with the rule named in the error):
- N1 send a region, then read it (S1, S2).
- N2 spawn with a region, then use it in the caller (S2).
- N3 join twice; use a handle after `join` (S3).
- N4 `FfiCall` inside a spawned entry (S5).
- N5 call `spawn` from a function without `CAP_TASK` (section 4).
- N6 channel capacity 0 and 65537 (S7).

Positive tests:
- P1 spawn/join returning an `i64` computed from scalar args.
- P2 send a region through a channel to a worker, which sums it and returns the result as `i64`.
- P3 `try_recv` on an empty channel returns `Empty`; after `close`, returns `Closed`.
- P4 `self_handle` on main is 0.

Each positive test runs under `tier0` (`selfhost/tier0/check_tier0.sh` pattern) and then `x64`,
and the outputs must match.

## 9. Things this spec does not allow, and why

- **Shared mutable state.** Rul has no opcode for memory visible to two tasks, and no CAS or fence
  opcodes. Adding them is a Rul spec change, separate from this document. Until then `Mutex` and
  atomics are not in `std`.
- **Closures.** A closure with captures needs the verifier to check the capture set on every
  spawn. v0 takes named functions only.

## 10. Open questions

- Q1: Is `Result<Owned<Region> | i64>` expressible in the current Rux type system, or does `recv`
  need two functions (`recv_region`, `recv_scalar`)?
- Q2: How does Rux lower a function reference to a Rul `func_id`, and can `spawn` take a generic
  `entry`, or must each entry be monomorphic?
- Q3: What is the order guarantee of a bounded MPMC channel with several senders? (FIFO per sender,
  global FIFO, or none.) Must be stated in Rul before the library promises it.
- Q4: Are `TaskSpawn`/`TaskJoin`/channel opcodes implemented on macOS and Windows backends?
- Q5: Does `join` return more than one `i64`? v0 assumes one.
- Q6: Is `CAP_TASK` granted by default to `main`, or must the program declare it?
