# Rux I/O v2: stackless coroutines (`Io.coroutine`), spec v2.0

Status (2026-12-21): spec only. No code, ISA or golden is changed by this document. It follows the I/O plan in
`rux-io.md` (v0, closed in its section 22). Its decisions are V2-1 to V2-5 (section 1). Its own order (`rux-io.md`
section 8, item v2) is changed where V2-1 says so. Nothing here is built; the work starts with the red tests in
section 6.

Terms. In this repository "coroutine" already names the stack-switching tasks of the runtime (`rux/rt/sys.S`,
the tasks section; `doc/TESTS.md`, Tasks). This document means something else by `Io.coroutine`: a stackless
state machine whose state is a region. The two are kept apart throughout. The task runtime is not changed by v2.

## 1. Decisions

Lead decisions, final. Each says what it means and why.

- **V2-1. Do not wait for `rux-native`.** The state-machine transform for `Io.coroutine` runs on the current lowering
  path: the Rux front end (`rux/rux.rux`) lowers a `coro fn` to ordinary Rul, which then goes through the existing
  assembler and verifier. No IR is built in v2.
  Why: `rux-native` does not exist. `git ls-files` has no file for it, and `rux-io.md` is the only file that names it.
  Waiting for it would block v2 with no end date.
  Change: the prerequisite that `rux-io.md` section 8 (item v2) states, "it needs the Rux IR (`rux-native`) to exist
  first", is withdrawn. `rux-native` stays an option to revisit later, not a gate.

- **V2-2. State lives in a region owned by the handle.** A suspended coroutine's live locals and its state tag are the
  fields of one region, owned by the `Io.coroutine` handle. No pointer into a stack frame exists. The region moves when
  the handle moves, as any region does.
  Why: Rul already has typestate for regions (`Owned`, `Leased`, `Moved`, rule S1). A region-backed state keeps every
  existing rule and adds no new kind of memory.
  Consequence: no lease of a region may be live across a suspend point (section 5).

- **V2-3. `Io.coroutine` runs on `Io.evented` only.** `io_coroutine` under `io_threaded` or `io_blocking` is a compile
  error (a new message; see section 9). `Io.blocking` and `Io.threaded` keep their current behaviour and get no
  coroutines in v2.
  Why: a suspended coroutine must be resumed by an event loop. Only `Io.evented` has one planned (D-P4). `Io.blocking`
  has no loop. `Io.threaded` already has a runtime for concurrency (tasks), and mixing a second model into it is not
  in v2.

- **V2-4. The v2 loop belongs to `Io.evented` and uses the explicit epoll calls already present.** The loop is driven by
  `SysEpollWait` (opcodes 0x79 to 0x84, `rux-io.md` section 7). Each resume re-checks the readiness of its descriptor
  with a zero-timeout `SysEpollWait` before it reads or writes. A readiness event is a hint, so a stale or repeated
  event does no harm.
  Why: a level-triggered descriptor can be ready for another reader, and an event can outlive the condition that caused
  it. Re-checking on every resume makes the result depend on the descriptor's state, not on the number of events.

- **V2-5. No fibers and no stack switching for `Io.coroutine`. D5 stands. No new Rul opcode unless the spec proves one
  is needed.** `Io.coroutine` allocates no native stack and never changes `rsp`. The existing task runtime
  (`sys.S`, tasks section) already switches stacks; v2 does not change it and `Io.coroutine` does not use it. A new
  opcode, if one is ever needed, is a separate decision for the user.
  Why: D5 excludes fibers and green threads. A stack switch would add a second scheduler beside the task runtime and
  would break the one-thread argument in `rux-io.md` section 14 (L20).

## 2. Prerequisites and their status

| Item | Status | Evidence |
|---|---|---|
| P1: `Io`, `Io.blocking` | met | `rux-io.md` sections 11, 22 |
| P2: `Io.threaded`, `Group`, `Future` | met on its gate; cancel points narrower than section 6 | `rux-io.md` sections 19, 22 (D-P2) |
| P3: `Queue`, `Select` | met on the reading in section 18 | `rux-io.md` section 18 |
| P4: `Io.evented` | met on its written gate only; the io-level event loop is NOT built | `rux-io.md` sections 16, 22 (D-P4) |
| P5: move `spawn`/`join`/`chan` to `std.io` | DEFERRED (not built) | `rux-io.md` section 22 (D-P5) |
| `rux-native` (IR) | does not exist | `git ls-files` has no such file; only `rux-io.md` names it |
| Rux front end emitting Rul | exists: `rux/rux.rux`; assembler `asm.rux`; verifier `vfy.rux` | file list; `rux.rux` has the `io_*` builtins |
| Stackless coroutine support | none: no `coro` keyword or `io_coroutine` in `rux.rux`, `x64.rux`, `vfy.rux` | grep of these three files |
| Io-level event loop for `Io.evented` | not built | `rux-io.md` section 14, D-P4 |
| `SysEpollWait`, `SysEpollCtl`, `SysEventfd`, `ChanBindEventfd` | exist on Linux x86_64 | `rux-io.md` section 16 |
| Fibers and stack switching | excluded (D5); the task runtime already switches stacks | `rux-io.md` section 9; `sys.S` tasks section |

Consequence. Of the prerequisites, only the Io-level event loop and the state transform are missing for v2. P5 is
deferred, and this spec does not wait for it (see section 9, question 1).

## 3. Shape of the feature

- `coro fn name(params) -> T { ... }` declares a coroutine body. It is not valid Rux today. The keyword is a proposal.
- `io_coroutine(io, name, args...)` starts one and returns a handle. Valid only when `io` is `Io.evented` (V2-3).
- `io_await_fd(ep, fd)` is a suspend point. It returns the count of ready events when `fd` is readable. Otherwise it
  suspends the coroutine until the loop resumes it (V2-4).
- `io_await(io, h)` collects the result of a finished coroutine, as for `Future` in `rux-io.md`. The handle is linear
  (S3): it is consumed by exactly one `io_await` or one cancel.

All four names are proposals. They are fixed when W2 (section 7) is written.

## 4. The state transform

### 4.1 Scope in v2

This is a working scope, not a V2-n decision. It can be changed by the user (section 9, question 4).

- A suspend point (`io_await_fd`) may appear only at the top level of a `coro fn` body. It may not appear inside a
  nested call, a loop or a branch, in v2.
- Locals may be any scalar or region the current front end accepts.
- A `coro fn` may call ordinary `fn` and `worker fn` values. It may not call another `coro fn` except through
  `io_coroutine`.

### 4.2 Example: an `async`-style function turned into states

Source (proposed syntax, not valid Rux today):

```
coro fn sum_two(ev: i64, ep: i64) -> i64 {
  let a = io_await_fd(ep, ev)     // suspend point 1
  let b = io_await_fd(ep, ev)     // suspend point 2
  return a + b
}
```

`a` is live across suspend point 2, so it is stored in the record. `b` is not live across any suspend point, so it stays
a plain local of the resume step. The record is a region owned by the handle. Its size is the largest live set, so it
is known at compile time, as the region declarations of `rux/tests/rux/evented_fd_evented.rux` already are.

Lowered form (illustrative pseudo-code, not Rux or Rul syntax):

```
record R (region, owned by handle H):
    state: i64 (0 start, 1 at point 1, 2 at point 2, 4 done)
    ep, ev: i64          // arguments, copied in at start
    a: i64               // live across point 2, so saved
    result: i64

poll(H):                              // called only by the Io.evented loop, one call at a time
    if R.state == 0: R.ep = <arg ep>; R.ev = <arg ev>; R.state = 1
    if R.state == 1:
        n = SysEpollWait(R.ep, buf, 0, 8, 0)     // zero timeout: re-check (V2-4)
        if n == 0: return Pending                // stay in state 1
        consume one event on R.ev                // read the eventfd
        R.a = n; R.state = 2
    if R.state == 2:
        n = SysEpollWait(R.ep, buf, 0, 8, 0)
        if n == 0: return Pending                // stay in state 2
        consume one event on R.ev
        R.result = R.a + n; R.state = 4
        return Ready(R.result)
    return Error(DONE)                    // state 4 or later: resumed after Ready
```

Each `SysEpollWait`, `read` and region access in the lowered form is an existing Rul operation. Only the state
dispatch and the `Pending` return are new, and both are plain control flow over the record.

### 4.3 Rules the transform must keep

- Every value live across a suspend point is saved in the record. No value is saved that is not live, so the record
  has no dead slots.
- A suspend point is a return from `poll` with `Pending`. A `Leased` region is never live at that return (section 5).
- Resumption always starts at the saved state. A state is never skipped.

## 5. Memory-safety argument

The claim: a `coro fn` that passes the verifier cannot touch memory it does not own, and the runtime does not reuse
a record that is still live. The argument is split into what the verifier checks and what the runtime must guarantee.

### 5.1 What the verifier and front end still check

- Region bounds: every record access is a region access, and region bounds are checked as for any region (the
  `min`/`max` declarations of a region). The transform does not add an unchecked access.
- Typestate: the record is `Owned` by the handle. It moves when the handle moves (V2-2). A moved handle cannot be used
  (S2, S3).
- Linearity of the handle: `io_await` or cancel consumes it once (S3). Negative test `err_coro_handle_twice` (section 6).
- Unawaited handle: a handle neither awaited nor cancelled before its scope ends is a compile error (S8). Test
  `err_coro_unawaited`.

### 5.2 What the transform must guarantee

- No lease across a suspend point. Whether the verifier already rejects a `Leased` region live at a `return` is not
  known; test `err_coro_lease_across` decides it. If the verifier does not reject it, the front end must, and the
  transform is not done until it does.
- Resumption after `Ready` returns an error and does not read the record (state 4 in section 4.2). Test
  `coro_done_resume_evented`.

### 5.3 What the runtime must guarantee

- One resume at a time. `Io.evented` runs on one thread (`rux-io.md` section 14, L20), and the handle is linear, so
  no two `poll` calls for one record overlap.
- A registration is removed before its record is released. A handle dropped while suspended removes its epoll
  registration first.
- A readiness event never causes a wrong result. The re-check of V2-4 makes a stale event harmless.
- A descriptor closed or reused while a coroutine waits on it is refused. A `sys_close` on a descriptor that has a
  waiting coroutine returns an error. This is a proposal, not yet a verified property (section 8).

### 5.4 What is not verified

See section 8. In short: the transform is checked by tests, not by a proof of equivalence; the descriptor-reuse rule
is a proposal; and progress (a coroutine whose descriptor never becomes ready waits forever, like a blocking
operation) is not checked, as section 9 of `rux-io.md` says for blocking operations.

## 6. Red tests to write first

These tests are NOT written by this document. They are the first step of the work (W1). Each has a proposed name and
expected result. Names and results are fixed when the programs are written. Runtime tests use a `.code` file and
exit with the value shown. Compile-error tests use an `.err` file: `rux` exits 1 with empty stdout (the
`check_rux.sh` convention for `NAME.err`).

Every runtime test is red today for one reason: `coro`, `io_coroutine` and `io_await_fd` are unknown to `rux`, so the
compile fails and the exit code is not the one shown.

| Name | Kind | Expected | What it tests |
|---|---|---|---|
| `coro_one_step_evented` | run, exit 3 | 3 | one suspend point; result returned after one event |
| `coro_locals_evented` | run, exit 21 | 21 | `a` stored across point 2 (10 + 11) |
| `coro_rewait_evented` | run, exit 23 | 23 | after one wake the descriptor is not ready again; the coroutine re-waits (V2-4) |
| `coro_move_evented` | run, exit 24 | 24 | the handle is moved into a worker and resumed there (V2-2) |
| `coro_fd_closed_evented` | run, exit 26 | 26 | `sys_close` on a waited descriptor returns an error; the coroutine sees it (5.3) |
| `coro_done_resume_evented` | run, exit 25 | 25 | a resume after `Ready` returns the DONE error and does not read the record (5.2) |
| `err_coro_threaded` | compile error (`.err`) | exit 1, empty stdout | `io_coroutine` under `io_threaded` is refused (V2-3) |
| `err_coro_blocking` | compile error (`.err`) | exit 1, empty stdout | `io_coroutine` under `io_blocking` is refused (V2-3) |
| `err_coro_lease_across` | compile error (`.err`) | exit 1, empty stdout | a lease live across `io_await_fd` is refused (5.2) |
| `err_coro_handle_twice` | compile error (`.err`) | exit 1, empty stdout | the handle is used after `io_await` (S3) |
| `err_coro_unawaited` | compile error (`.err`) | exit 1, empty stdout | a handle neither awaited nor cancelled (S8) |
| `err_coro_nested_suspend` | compile error (`.err`) | exit 1, empty stdout | `io_await_fd` inside a nested call or a loop (4.1) |

Not given an exit code yet: a dropped handle with a registration (5.3). Its observable effect needs a design first.

## 7. Order of the work, with gates

Each step has a gate. A step does not start until the gate before it has passed.

- **W0. This spec.** Gate: the user accepts or changes V2-1 to V2-5 and section 9.
- **W1. Red tests (section 6).** Gate: each red test fails for its stated reason; `check_rux.sh` reports exactly as
  many failures as there are red tests, and the rest stay green (the 197 existing tests of section 21 of `rux-io.md`).
- **W2. Front end: parse and type `coro fn`, `io_coroutine`, `io_await_fd`; refuse the four `err_coro_*` cases.**
  Gate: all `err_coro_*` tests pass with their `.err` text. The run tests stay red, now for run reasons.
- **W3. Transform with one suspend point, no loop.** Gate: `coro_one_step_evented` exits 3 under `Io.evented`.
  Bootstrap runs and the size of asm, vfy and x64 is recorded (it changes, since the compiler changes).
- **W4. Locals across suspend points.** Gate: `coro_locals_evented` exits 21. `err_coro_lease_across` passes, and
  `err_coro_nested_suspend` passes.
- **W5. Re-check and the descriptor rule.** Gate: `coro_rewait_evented`, `coro_fd_closed_evented` and
  `coro_done_resume_evented` pass. The existing `evented_fd_evented` still exits 2 and `chan_bind_evented` still exits 10.
- **W6. Move, and close-out.** Gate: `coro_move_evented` exits 24. `check_rux.sh` has zero failures. No golden changed
  except new ones. `rux-io-v2.md` status is updated with the evidence.

Any step that breaks an existing test stops, and the cause is written here before the next step.

## 8. What is not verified

- The transform is correct by tests only. No proof of equivalence with the source semantics exists.
- Progress: a coroutine waiting on a descriptor that never becomes ready waits forever. This is the same as a blocking
  operation (`rux-io.md` section 9), documented, not checked.
- Fairness among coroutines on one `Io.evented` loop. Not specified.
- The descriptor-reuse rule (5.3) is a proposal. It has no negative test yet.
- Platforms other than Linux x86_64. Pending CI, as in `rux-io.md` section 14.
- The state transform for suspend points inside nested calls and loops: out of v2 by 4.1.
- Timing of the readiness re-check under load.
- The scratch cells (D12-17, D12-28, D12-31) are one region each for all coroutines. Two threads cannot share them: the verifier refuses a thread that
  resumes a coroutine (D12-40).

## 9. Open questions for the user

1. **P5 ordering.** `rux-io.md` section 8 says v2 comes after P5. P5 is deferred (D-P5). This spec does not wait for
   it, because `Io.coroutine` is a new builtin and does not move `spawn`, `join` or `chan`. Confirm, or name the reason
   P5 must come first.
2. **Stack switching.** V2-5 forbids stack switching for `Io.coroutine`. The task runtime already switches stacks. This
   spec leaves it unchanged. Confirm that reading.
3. **Cancellation at a suspend point.** Undecided. The options are: check `io_cancelled` at each re-check (the D-L5c
   non-blocking form), or leave a suspended coroutine uncancellable in v2.
4. **Scope of suspend points (4.1).** Top level only, in v2. Confirm, or name the case that must be allowed.
5. **Spelling.** `coro fn`, `io_coroutine`, `io_await_fd` are proposals.
6. **Error numbers.** The highest `K_S` message in `rux/rux.rux` is `K_S639`. The new messages take `K_S640` on.
7. **Exit codes in section 6** are proposals.
8. **`rux-native`.** Left as an option (V2-1). Decide whether it is ever built.

## 10. Status

Implemented on branch `rux-io-v2-impl` (W2 to W6, one commit per step; see section 12 for every decision). The 12
section-6 tests pass, except that `coro_move_evented` was corrected (D12-34). Gates at the end of W6: `check_rux` 214
pass, 0 fail; `check_x64` 291/0; `check_vfy` 217/0 and 684/0; `check_cli` 115/0; `check_summary` 1169 same, 0 different;
`check_bench` 83/0; tier0 30/0 and 20/0; `bootstrap.sh` stage 2 == stage 3, sizes unchanged (asm 391009, vfy 506997,
x64 318470). Done on 2026-12-28: cancellation (V2-7, D12-38) and the results of a failed wait (D12-39).
No new Rul opcode was added, so section 5 has no ISA change record.

## 11. Decisions on section 9 (lead, final)

Each question of section 9 is answered here. The answers are binding for the v2 work; a change needs a new decision.

- V2-6 (answers 1 and 2). v2 does not wait for P5. `Io.coroutine` is a new builtin and moves nothing; P5 stays deferred
  (rux-io.md section 22, D-P5). Stack switching stays as it is for tasks (the runtime, D-P1). `Io.coroutine` itself never
  switches stacks, as V2-5 says.
- V2-7 (answer 3). A suspended coroutine is cancellable. At each re-check, a coroutine calls `io_cancelled` first, as the
  non-blocking form of D-L5c. Reason: a coroutine that cannot be cancelled would hold a descriptor for ever, and the
  cancel signal already exists. The cost is one channel try-receive per re-check.
- V2-8 (answer 4). Suspend points are at the top level of a `coro fn` body in v2. A suspend point inside a nested call or
  inside a loop is a compile error (a negative test is required). Lifting this is a later decision.
- V2-9 (answers 5 and 7). The spellings `coro fn`, `io_coroutine`, `io_await_fd` and the exit codes of section 6 are
  accepted as proposed. Each one can still be renamed before the first red test is committed.
- V2-10 (answer 6). The new error messages start at `K_S640`.
- V2-11 (answer 8). `rux-native` is not built for v2. It is revisited only if the v2 gates show that the current lowering
  path cannot express the transform.

## 12. Decisions taken during the implementation (W1 to W6)

Each decision the spec does not cover, with what the code does and why. Numbered D12-n in the order taken.

**W1 (red tests, done).** Baseline on the unchanged tree (branch rux-io-v2-impl from 43b22c5): check_rux 202 same, 0 fail
(the 197 of section 7 was an older count); bootstrap ok, stage 2 == stage 3, asm 391009, vfy 506997, x64 318470 bytes;
check_x64 291/0; check_vfy 217/0 and 684/0; check_cli 115/0; check_summary 1169 same, 0 different; check_bench 83/0;
tier0 30/0 and 20/0. check_issue (bash) is 199 same, 47 different, 69 unsupported on the unchanged tree: pre-existing,
not caused by v2.

- D12-1. Twelve red tests are in `rux/tests/rux`: six run tests (`coro_*_evented`, with `.out` empty and `.code`)
  and six compile errors (`err_coro_*`, with `.err`). Each fails today with `expected a declaration ...; found \`coro\``
  (run tests and the err tests whose stderr differs) and nothing else.
- D12-2. Surface, as used by the tests: `coro fn name(params) -> i64 { ... }`; `let v = io_await_fd(ep, fd)` at the top
  level of its body is the only suspend form; `io_coroutine(io, name, args...)` returns a handle; `io_await(io, h)`
  collects the result; `io_status(io, h)` polls once (D12-4). These are the names of section 3, accepted by V2-9.
- D12-3. The handle is a Future of kind coroutine: it reuses the existing linearity messages K_S593 ("a future was
  already awaited or cancelled") and K_S594 ("a future is neither awaited nor cancelled before its scope ends").
  Reason: the Future machinery of `rux.rux` already enforces S3 and S8; a second copy would drift.
- D12-4. `io_status(io, h)` on a coroutine handle polls once, with the zero-timeout re-check of V2-4: it returns 1 while
  the coroutine is suspended, 0 when the poll reaches Ready (the result stays in the record until `io_await`), and 5 when
  the coroutine was already Ready (DONE error, the record is not read). Reason: the test programs must drive a
  coroutine from `main` without blocking; `io_status` is the non-blocking check the Future API already has.
- D12-5. New messages (K_S640 on, as V2-10): K_S640 "io_coroutine runs only on Io.evented:" (with the token);
  K_S641 "io_await_fd must be the value of a top-level let in a coro fn:"; K_S642 "a lease is live across a suspend
  point:". The lease rule is checked before the top-level rule, so a suspend point inside a `lease` block reports K_S642.
- D12-6. `io_coroutine` starts the coroutine eagerly: it runs the body to its first suspend point (or to Ready) before it
  returns the handle. Reason: under Io.evented an io operation runs inline on the one thread (L20); this matches
  `io_async`.
- D12-7. A `sys_close` on a descriptor that has a waiting coroutine returns -16 (EBUSY) and leaves the descriptor open
  (test `coro_fd_closed_evented`). The spec says "the coroutine sees it"; the test realizes it as the refused close
  being the value the caller sees, and the coroutine then completes on the still-open descriptor. This is the 5.3
  proposal and has no other evidence; it is implemented in W5 or reported.
- D12-8. `coro_resume(h)` is a builtin valid only in a `worker fn`, and `io_async(io, f, h)` may take a coroutine handle
  as its one argument (the move of V2-2). Reason: the spec needs "moved into a worker and resumed there" and names no
  builtin for the resume. This is the one new builtin beyond section 3; it is decided here, in W6.
- D12-9. Rewait (`coro_rewait_evented`): with the eager start and io_status polls from `main`, the coroutine's second
  suspend point is polled after its first wake has been consumed, and is not ready again: it re-waits (V2-4). The test is
  deterministic in both result and path, because no thread is involved.

**W2 (front end, done).** Parse and type of `coro fn`, `io_coroutine`, `io_await_fd`, and the handle; the six `err_coro_*`
tests pass with their text. The six run tests stay red, now for run reasons (the stub of D12-14).

- D12-10. The handle has an internal type `Y_CORO` (13), a future kind: `fut_is` counts it, so S3 and S8 come from the
  existing Future machinery (K_S593, K_S594) unchanged. A handle's runtime value is the coro fn index + 1 (the site).
- D12-11. The Io kind of a let-bound Io is kept in r_grp cell 2 of its variable (12 is `io_evented`, 7 threaded, 1
  blocking). `io_coroutine`, `io_status` and `io_await` on a handle accept only a let-bound evented Io; otherwise K_S640 at
  the builtin's token. Reason: under Io.evented the tag is a runtime value, but the origin is known statically from the
  let.
- D12-12. A coro fn is marked by FN_WORK = 3 (the worker marker is 1). FN_FLAGS is not used, because several places
  compare it by exact value. A direct call of a coro fn is K_S644 (the coro fn is started only by io_coroutine).
- D12-13. Message numbers: K_S640 to K_S645 and K_S650 to K_S652 as in D12-5 and their use below; K_S646 to K_S649 are the
  keywords `io_coroutine`, `io_await_fd`, `coro`, `coro_resume`; K_S651 is "a coro fn must return i64"; K_S654 is the
  argument count of `io_await_fd`. The lease check (K_S642) comes before the top-level check (K_S641) (D12-5).
- D12-14. W2 stub. `io_await_fd`, `io_coroutine`, the handle's status and await, and `coro_resume` lower to constants and set
  `G_CORO_STUB`; `lower_all` then stops with K_S653 before any output is written. So no program with a coroutine compiles
  to Rul in W2. Removed in W3, which replaces every stub.
- D12-15. Top-level suspend point: `G_SUSPOK` is 1 only while lowering a top-level `let v = io_await_fd(..)` of a coro fn
  (`rx::suspok`, called from `lower_fnbody`). Any other place is K_S641.
- D12-16. W3 transform, as built. The poll of a coro fn is one Rul `Func` with the coro fn's name, returning 1 (pending),
  0 (ready, result in the record) or 5 (done). The Rul signature has no parameters (FN_NPARAM 0): io_coroutine stores the
  arguments in the record (CO_P0 + i). Only i64 parameters are allowed (K_S658); at most 4 (K_S534).
- D12-17. Record layout and regions: CO_STATE 0, CO_RESULT 1, CO_EP 2, CO_FD 3, CO_P0 4 + i, CO_DONE 4095. A record is
  a region with flag RG_GEN (16) and R_OWNER = coro fn + 1; the compiler-declared regions are skipped by name lookup.
  Slots are taken from 63 down among the unused ones (K_S659 when none is free). Two scratch regions are shared by all
  coroutines: an 8-byte u8 region (the eventfd read) and a 16-word i64 region (the epoll output).
- D12-18. Slots and bounds of the generated regions are virtual number tokens (TK_END -1, value in TK_START). `putt`,
  `tkint` and `tkeq` read them as numbers. No token text is needed.
- D12-19. The eventfd counter is read as 8 bytes (SysRead into the u8 region) and assembled as the sum of byte_j << 8j
  with Cast, Shl and BitOr. No new opcode is needed, so section 5 stays as it is.
- D12-20. Rul has no `CmpLe`. The guard "segment k runs when state <= k" is `CmpLt state (k+1)`.
- D12-21. The io_await loop breaks when the poll is not pending: `MaskNot` of the `CmpEq` against 1, then `BrIf`. A
  mask is never compared with an integer (the verifier rejects that).
- D12-22. The suspend point (V2-4): a zero-timeout re-check of the epoll set, then a pending return that stores the
  state, the epoll and the waited descriptors, or a ready read of the eventfd. io_await waits blocking (timeout -1) on the
  record's epoll descriptor between two polls. CallArg is emitted right before SysEpollWait (verifier rule).
- D12-23. Segment tracking: a `let` records its segment in V_SLOT. A use of a let of an earlier segment is K_S657 and a
  `var` in a coro body is K_S661 until W4 (the state save of W4 removes both). Two new messages: K_S656 (a second live
  handle of the same coro fn, checked on r_grp cell 1) and K_S660 (a coro fn without an i64 return).
- D12-24. Harness fix in `rux/check_rux.sh`: the expected `.rl` (`want.rl`) is removed for each test. The scratch
  directory is shared by all tests, so a golden of one test was compared with the output of the next. This was latent
  before W3 (the tests did not reach that line); it is fixed here.
- D12-25. W3 gate state: bootstrap ok, stage 2 == stage 3, sizes asm 391009, vfy 506997, x64 318470 (unchanged, since
  rux.rux uses no coroutine). check_rux: pass 210, fail 4. `coro_one_step_evented` and `coro_done_resume_evented` pass.
  Still red: the three W4 tests (K_S657, the locals) and `coro_fd_closed_evented`, which hangs in the blocking epoll
  wait of io_await after its eventfd is closed (the wake-up on a closed descriptor is W5).
- D12-26. W4, locals across suspend points. The record has one slot per top-level `let` of the body, after the
  parameters (`coro_lets` counts them; slot = CO_P0 + np + k). A top-level `let` of type i64 keeps its value there
  (`coro_save`, right after the statement, in the same guard block). Each guard reloads every i64 variable of the body
  so far from its slot (`guard_open`), so the next segment sees the saved values. Block lets are popped at block end,
  so they never reach the record. A `let` of another type used after a suspend point is still K_S657 (it is not saved).
  `var` in a coro body is still K_S661 (not part of W4).
- D12-27. Test state after W4: bootstrap ok (asm 391009, vfy 506997, x64 318470, stage 2 == stage 3). check_rux: pass
  212, fail 2. `coro_locals_evented` passes (exit 21); `err_coro_lease_across` and `err_coro_nested_suspend` pass.
  `coro_rewait_evented` already passes (exit 23), although section 7 places it in W5; its re-wait needs no cancellation.
  Still red: `coro_fd_closed_evented` (W5, hangs as in D12-25) and `coro_move_evented` (W6, `io_async` of a coroutine
  handle, K_S592).
- D12-28. W5, the descriptor rule (5.3, D12-7), built as a compile-time-shaped runtime check. Only in a program with a coro
  fn (`G_CORO_RES`, a one-word i64 region declared by `coro_setup`): `sys_close(fd)` first stores 0 in that cell; each
  coro fn's record whose state is in 1 .. CO_DONE-1 (suspended) and whose CO_FD equals fd stores -16; the real close
  runs only while the cell is 0; the value of the expression is the cell. Programs without coroutines compile as before.
  Rul has no integer select, so the cell carries the result. The result is a temporary (the destination of the `let` is
  not used by this path).
- D12-29. (Done later, D12-38.) W5, V2-7 (cancellation at each re-check, `io_cancelled`) is NOT implemented. It needs the Io value in the record
  and the io_cancelled lowering, and no test of section 6 covers it. It stays open; section 9 of this document is the place
  to decide it. A cancelled suspended coroutine currently waits like a blocking operation.
- D12-30. Test state after W5: check_rux pass 213, fail 1 (`coro_move_evented`, W6). `coro_rewait_evented` (23),
  `coro_fd_closed_evented` (26) and `coro_done_resume_evented` (25) pass; `evented_fd_evented` exits 2 and
  `chan_bind_evented` exits 10 (both pass in check_rux).
- D12-31. W6, `coro_resume(h)` (D12-8) is a worker-only builtin of one i64 argument: the site value `h` (1 + the coro fn
  index) selects the coroutine by a chain of `If`s, and the matching one is awaited to its result (the same loop as
  io_await, `coro_await_loop`). The result goes through the one-word cell G_CORO_RR. Other sites are not awaited.
- D12-32. `io_async(io, f, h)` accepts a coroutine handle as an argument: the handle is passed as its site value (an
  i64) and is consumed (LIN bit 2), so a second use is K_S593. Any other future argument is still K_S592. The move
  is decided here; the spec names the move (V2-2) but not the mechanics.
- D12-33. Regions for the workers. A generated region (RG_GEN) is taken by a worker whatever its minimum (the `reg_worker_ok`
  rule). A coro poll takes the regions a worker takes (the footprint of `put_fn_table` is filtered as for a worker), so a
  worker can call the poll: the verifier requires the callee's footprint to be inside the caller's. A user region
  (`msg`) is not in a poll's footprint: a coro body that uses a user region is a verifier error, not a compile error
  (not tested).
- D12-34. Test correction. `coro_move_evented.rux` ended with `return io_await(io, f)`. In this compiler the value of
  `return` in the entry function is not the exit code (`entry fn main() -> i64 { return 7 }` exits 0), only sys_exit
  is, and the test's `.code` is 24. The source now ends with `sys_exit(io_await(io, f))` and `return 0`. The intent and the
  expected exit code are unchanged.
- D12-35. The sys_close cell and the coro_resume cell are shared (see section 8). A `sys_close` on a waited descriptor
  is the only use of the close cell. `coro_resume` in a worker and the `io_await` of main use separate paths.
- D12-36. Gate state at the end of W6: `check_rux` 214 pass 0 fail (all section-6 run tests exit with their values). The other
  gates are listed in section 10. `check_summary` prints "cannot open" for two `examples/desktop_host` files that are not
  in this worktree; the count (1169 same, 0 different) is the same as the baseline.
- D12-37. Replaces the first sentence of D12-33. A task thread starts every region with length 0, so a spawned worker
  does not take a generated region whose minimum is above 0 (arena and generic storage, coroutine regions). The same
  default list is given to a function without an `effects` clause that a spawned worker can reach through calls. A worker
  that receives a coroutine handle runs inline only: it keeps the generated regions, and `io_async` or `io_concurrent`
  with a handle emits no `TaskSpawn` and requires an `Io.evented` value.
- D12-38. V2-7, cancellation (2026-12-28). `io_cancel(io, h)` on a coroutine sets the word CO_CANCEL (4) of the record and then waits for the end of the coroutine,
  as `io_await` does. `io_await_fd` looks at that word before the epoll set; when it is set it clears it and gives -125 (ECANCELED), and the coroutine goes on, so it
  can close its descriptors and return early. Like the token of a worker (D-L5c) one cancel is seen once: a coroutine that ignores -125 and waits again does wait. An event
  that is there at that moment stays in the descriptor. `io_coroutine` clears the word (D-L5h). Consequence example: `if n < 0 { return sys_close(ev) }`. Other choice: the hidden
  channel of D-L5. Not taken: a coroutine runs only on the thread of its handle (D12-37), so a word of the record does the same without one of the 16 channels, and no Io value is needed
  in the record. Parameters now start at CO_P0 = 5.
- D12-39. The value of `io_await_fd`. A positive number is the counter of the eventfd. A negative one is an error: -125 cancelled, the error number of the epoll wait
  or of the read, or -22 when the read did not give the 8 bytes of a counter. Before this a failed read gave the bytes that an earlier read, perhaps of another coroutine, had left in the shared
  buffer: with two descriptors in one epoll set, the event of the second woke the coroutine of the first with a wrong count (test `coro_two_fds`). Now a read that gives -11 (a non-blocking
  eventfd without an event) leaves the coroutine pending. CO_FD is reset after the wait, so a coroutine may close the descriptor it had waited for.
- D12-40. The shared scratch cells stay shared (chore plan I2). They could be in use twice at the same time only in two threads. A coroutine handle given to `io_async` runs the worker
  inline (D12-37), and a worker started in a thread cannot poll a coroutine: the regions of a coroutine have a minimum length above 0, which a thread does not have, so vfy refuses the program. Tests:
  `err_coro_thread_spawn`, `err_coro_thread_both`. Cells of its own for each coroutine would cost two of the 64 region slots and change nothing. If coroutines ever move to
  threads, this must be done first.
- Tests of D12-38 and D12-39: `coro_cancel_evented`, `coro_cancel_stop`, `coro_cancel_ready`, `coro_cancel_again`, `coro_two_fds`, `coro_bad_fd`. All but `coro_cancel_again` were red before.
