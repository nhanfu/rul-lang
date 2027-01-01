# Plan: errors of system calls as values that must be handled

Status: P1, P2, P3 and `res_open_at` of P4 are built (section 2.4), and since 2026-12-27 also R7' and phases Q1 and Q2 (section 11), and since 2026-12-28 phases Q3 to Q6. The rest is a plan. Section 12 (2026-12-28, planned) adds allocation errors as values and `try` (phase Q9). Written 2026-12-26 at head `256165fa`; section 1 describes the state at that commit.

Revised 2026-12-27 at head `db7227f5` (section 11): the owner decided that an error that comes from outside the program must come back as a value that the program can handle
and recover from, and must not end the program. So rule R7 is replaced by R7' (section 2.3), the list of calls grows into phases Q1 to Q8 (sections 3.2 and 7), and section 9 has new
questions. R7' is built on the branch `claude/master-plan-issues` (section 11); `develop` still checks R7 until that branch is merged.

Files read: `doc/rul_isa_card_v1.md` (sections 4 to 6 and the shared library note), `doc/rul_spec_v1.md` (by search), `doc/design/rux-io.md`, `rux-types.md`,
`rux-data-types-plan.md`, `highlevel.md` (parts), `rux-proof.md` (D-M16, D-P65 notes, D-P86 to D-P102, parts), `cost-coverage.md`, `cost-clauses.md`, `cost-format.md`,
`crosskernel-and-cost.md`, `rux-diagnostics.md` (part), `stdlib/zig/result.rux`, `stdlib/zig/option.rux`, `examples/employee/employee.rux`, `rux/rux.rux` (the union switch check,
the future checks, the message table, by search), `rux/build/ruxc` (the script), `rux/tests/rux/enum_payload_match.rux`, `enum_bad_arm.rux`.

## 0. Summary

| Item | State today | Plan |
|---|---|---|
| failed system call | a negative `i64` (`-errno`), checked by hand or not at all | a value of a linear type `SysResult` with `Ok(i64)` and `Err(i64)` |
| forgotten check | builds | compile error |
| missing arm | refused by the proof only | compile error in `rux` |
| wrong handling of `Err` | builds | still builds; a `requires` on an exit helper can fix the exit code |
| recovery after an error (create the file, retry on `EINTR`) | refused by R7, so such code keeps the `-errno` call | allowed by R7' when the arm looks at the error (section 2.3) |
| an error from outside the program | the `-errno` calls, or exit or `return Err` | a value on every system call that can fail (section 3) |
| certificate, kernel, `check.py`, Lean | | no change |

## 1. Current state

### 1.1 Return values

- System calls return a count or a descriptor, or `-errno` (`rul_isa_card_v1.md`, for example `SysArgv`). Channel calls use the same convention (`-32`, `-11`).
- The program checks by hand. `examples/employee/employee.rux` compares with `NOT_FOUND = -2` and `EXISTS = -17` in `open_temp` and `open_file`, then ends with `stop(3, ..)`.
- Nothing forces a check. A call may stand alone as a statement: `sys_close(fd)`, `unlink(..)` in `drop_temp`.
- The generator has no fact about the result of a system call (`rux-proof.md`, section on D-P65: "`sys_read` returns at most n" is not known). A length taken from a result
  needs a guard.

### 1.2 Traps and failed contracts

- A trap ends the program and cannot be caught by it. The ISA freezes the codes 70 to 76. Later documents add 77 (`recv_val` without a value, `rux-io.md` L23) and 78 (stack
  limit, `highlevel.md`); 75 is also a blocked program.
- In a `--shared` library a trap of an exported function comes back to the C caller as a status. Rux code cannot read it.
- A failed contract ends with 63. `sys_exit` clamps its code to 0 to 63, so a program's own `sys_exit(63)` looks the same (D-M16, D-M38).

### 1.3 Exceptions and `Result`

There are no exceptions. Searched with `git grep` for `exception`, `catch`, `throw`, `catchable`, `unwind` in `doc/design`, `doc/rul_spec_v1.md`, `doc/rul_isa_card_v1.md` and
`stdlib`: the hits are the English word "exception" only.

**A `Result` type does exist.** Searched for `Result`, `Option`, `Ok(`, `Err(` in the tree. The request for this plan assumed that there is none; that is not so.

| Place | What it is |
|---|---|
| `stdlib/zig/result.rux` | `struct Result<T> { good: i64, code: i64, val: [T; 1] }` with `ok`, `fail`, `is_ok`, `get`, `error`, `get_or`. `get` on a failure calls `std::panic()` (exit 70) |
| `stdlib/zig/option.rux` | the same form for `Option<T>` |
| `rux-data-types-plan.md` D-D8, D-D35 | `Option` and `Result` are library types, `?` is deferred, `Result<T>` has an `i64` error code |
| `rux-types.md` T4 | `enum Res { Ok(i64), Err(i64) }` needs no own mechanism |

What it does not do: it is not an enum, nothing forces a look at it, a wrong `get` is found only when the program runs, and no system call returns it. So there is no `Result`
in the sense of this plan, and the name is taken (decision E1).

`rux-data-types-plan.md` also says that an enum with data is not used because the proof does not cover `switch`. That is out of date: D-P94 and D-P95 of `rux-proof.md` put
`switch`, also over a union, into the proof.

### 1.4 What enums with data can do today

- `enum NAME { m, m(i64, ..) }`; payloads are `i64` only (`rux-types.md` U1).
- A value of such an enum exists only as an element of a region `arena R: NAME slot S len N` (U2). It cannot be a local, a parameter or a result. `fn f() -> Res` is refused
  with `unknown type` (probe).
- Payload names are readable only inside their arm.
- A `switch` without `else` that misses a member: `rux` itself accepts it; the proof refuses it (`the cases leave a gap and there is no else`), and `ruxc --allow-unverified`
  builds it, and the run takes no arm (probe: exit code 5, the value from before the `switch`). D-D5 asks for a compile error.
- A region starts with zeros, so an element that was never written reads as the first member. With `Ok` first it would read as `Ok(0)`.

## 2. Proposal

### 2.0 Decisions taken (recorded by the lead; the user delegated them)

- E1: the type is named `SysResult`. `Result` stays the generic struct of `stdlib/zig/result.rux`.
- E2: a `SysResult` is stored as one integer, the word that the system call returns, not as a region.
- E3: the `Err` arm must exit or return the error to its caller. **Replaced on 2026-12-27** by E3': the `Err` arm may go on (recover, retry, turn the error into
  a result). Rule R7' (section 2.3.1) adds that it may not ignore the error without looking at it; the owner chose R7' on 2026-12-27. The owner's words: avoid crashing the app because of errors that do not belong to the
  program.
- E4: the `-errno` functions stay.
- E5: a missing arm is a compile error.
- There is no propagation shorthand (no `?`). Still true; section 9 E9 weighs one for a later phase.
- The first I/O function to convert is file open: `res_open_at` beside `sys_open_at`.
- The first run covers P1, P2, P3 and the part of P4 that is about `res_open_at`.

### 2.1 The type

A built-in type with the two members of an enum with data:

```
SysResult.Ok(n)      n >= 0
SysResult.Err(e)     e < 0, the value -errno
```

**Representation: one word**, the word that the system call returns today. Negative is `Err`, the rest is `Ok`. So there is no tag, no region, no new opcode, no change of the
ISA, and a function can return it, which a union region value cannot (1.4). The six calls of section 3 have no negative success value.

The errno stays negative, so that constants such as `NOT_FOUND = -2` keep their meaning. In the first version the payload of `Ok` is `i64` only. A `Result<T>` for other
types would need union values as locals and results, and a second type parameter for the error (D-D20 allows one). Neither is in this plan.

### 2.2 Use

```
fn open_data(n: i64) -> SysResult
  requires 1 <= n && n <= 4000
{
  return res_open_at(AT_FDCWD, path, 0, n, O_RDONLY, 0)
}

entry fn main() -> i64 {
  let r = open_data(8)
  switch r {
    SysResult.Ok(fd) => { sys_close(fd) }
    SysResult.Err(e) => { sys_exit(3) }
  }
  return 0
}
```

This form compiles (section 2.4).

### 2.3 Rules

Linear, after the precedent of `Future` (`rux-io.md` S3, S8, L8).

| # | Rule | Difference from `Future` |
|---|---|---|
| R1 | A `SysResult` is bound by `let`, or returned at once. A call that drops it is an error | same |
| R2 | It is consumed exactly once, by `switch` or by `return r` | `return` is new: a future cannot be returned (K_S601) |
| R3 | It is consumed in the block where it was bound. Leaving the block, `return`, `break` or `continue` before that is an error | same |
| R4 | No `var`, no assignment, no arithmetic, no comparison, not in a region, not through a channel, not a parameter, not in a contract | parameters may come later |
| R5 | The `switch` has the arm `Ok(name)` and the arm `Err(name)`, and no `else`. A missing arm is a compile error of `rux` | stricter than a union `switch` today |
| R6 | The payload of `Ok` has a name only in the `Ok` arm, and that of `Err` only in the `Err` arm | same as a union |
| R7 | (built on `develop`, to be replaced by R7') Every path of the `Err` arm ends with `sys_exit`, a call of a `noreturn` function, or `return SysResult.Err(x)` | new |
| R7' | (decided, not built) The `Err` arm is not empty, and every path of it that does not end in `sys_exit`, a `noreturn` call or `return SysResult.Err(x)` reads `e` first (section 2.3.1) | new |
| R8 | `return SysResult.Ok(x)` must prove `0 <= x`; `return SysResult.Err(x)` must prove `x < 0` | ordinary obligations |

No short form that passes an error on (no `?`), as in D-D8.

**The cost of R7.** A program cannot go on after an error. `open_file` of the employee example goes on when the file is missing and the command is `add`, and a loop that
repeats a call after `EINTR` or `EAGAIN` is the same case. Such code keeps the `-errno` call (decision E3). The other choice, any code in the `Err` arm, lets an empty arm
pass, which is the forgotten check again with more words.

The cost is real in the tree: `io::write_all_buf` of `stdlib/io.rux` repeats `sys_write` after a short write and stops on `EINTR` (`-4`); it cannot use `res_write` under R7.
A server that gets `EAGAIN` from a socket must wait and try again, not exit. That is why R7 is replaced.

#### 2.3.1 R7': recovery allowed, silence refused (decided 2026-12-27, not built)

The goal: an error from outside the program never ends the program unless the program says so, and it is never dropped without a look.

**Rule.** In the arm `SysResult.Err(e) => { .. }`:

1. The arm is not empty.
2. A path of the arm that ends in `sys_exit`, in a call of a `noreturn` function or in `return SysResult.Err(x)` is accepted as today (R7). It need not read `e`.
3. Every other path must **read `e`** before it leaves the arm. Leaving means: falling through to the statement after the `switch`, `break`, `continue`, `return` of a value
   that is not `SysResult.Err(..)` (also `return SysResult.Ok(..)` in a function with the result `SysResult`), or `return` from an `i64` function.
4. A read of `e` is: `e` in the condition of an `if`, `while`, `break if`, `continue if` or `switch`; `e` as an argument of a call; `e` in the value of a `return`. A condition
   counts for every branch below it, so `if e == ENOENT { .. } else { .. }` reads `e` on both branches. `let x = e` alone is not a read (a copy is not a decision), and
   the copy is not followed (decision E3'b of section 9, 2026-12-27).

The checker is a path walk over the arm, the same walk as `rx::sr_paths` and `rx::sr_ends` in `rux/rux.rux` (around lines 4700 to 4790) with one more bit: "has `e` been
read on this path". The messages `K_SR_FALL` and `K_SR_PATH` (lines 1321, 1322) change to say "reads `e` or ends in an exit"; they stay checks of `rux` and hold with
`--no-check`, `--dev`, `--no-kernel` and `--allow-unverified`, as R1 to R7 do today.

**What it lets through, on purpose.** A program that reads `e` and then does the wrong thing builds, as a wrong `sys_exit(0)` builds today. The rule finds the forgotten
check, not the wrong one. A deliberate "ignore every error" must be written so that a reader sees it: a call such as `io::ignore(e)` (a library function with
`requires e < 0` and an empty body) is the recommended form, because it is easy to search for. `if e < 0 { }` also reads `e`; it is legal and ugly, and a review finds it.

**Examples that R7' accepts and R7 refuses.**

```
# create the file when it is missing (employee example, command `add`)
let r = res_open_at(AT_FDCWD, path, 0, n, O_RDONLY, 0)
switch r {
  SysResult.Ok(fd) => { use_file(fd) }
  SysResult.Err(e) => {
    if e == ENOENT {
      create_empty(path, n)
    } else {
      die_open(3)
    }
  }
}

# write all bytes, try again on EINTR, at most 8 rounds; the loop needs @bound as every loop does
var off = 0
var left = n
loop @bound(8) {
  let w = res_write(fd, buf, off, left)
  switch w {
    SysResult.Ok(k) => {
      off = off + k
      left = left - k
    }
    SysResult.Err(e) => {
      continue if e == EINTR
      return SysResult.Err(e)
    }
  }
  break if left <= 0
}
```

`res_write`, `ENOENT` and `EINTR` do not exist yet: they are part of phases Q1 and Q2 of section 3. `create_empty`, `use_file` and `die_open` stand for functions of the program.

**Tests on `develop` whose result changes** (`rux/tests/rux/`, read on 2026-12-27):

| Test | Under R7 | Under R7' | Why |
|---|---|---|---|
| `err_res_arm_empty` | refused | refused | empty arm (point 1) |
| `err_res_arm_falls` | refused | refused | falls through, `e` not read |
| `err_res_mod_falls` | refused | refused | calls `res_file::put(0, 1)`, `e` not read |
| `err_res_arm_return` | refused | refused | `return 0` without reading `e` |
| `err_res_arm_ok` | refused | refused | `return SysResult.Ok(0)` without reading `e` |
| `err_res_arm_one_path` | refused | accepted | `if e == 0 - 2 { sys_exit(4) }`, then falls through after reading `e` |
| `err_res_arm_else_path` | refused | accepted | both branches are below the condition on `e` |
| `err_res_arm_early` | refused | accepted | `return 0` below `if e == 0 - 2` |
| `err_res_arm_break` | refused | accepted | `break` below `if e == 0 - 2` |
| `err_res_arm_continue` | refused | accepted | `continue 'outer if e == 0 - 2` |
| `err_res_arm_loop` | refused | accepted | `break if e < 0` reads `e` |

So six refusal tests become run tests (with a `.code` file), and the five that stay refused get the new message. Each flip is a written reason in the commit, as section
8 asks.

**Are proofs still sound?** Yes, by the same argument as section 6. The `switch` is lowered to `if r < 0 { let e = r .. } else { let n = r .. }`, and the generator and the
kernel see an ordinary `if` whose two branches may now both fall through. That is the case of every `if` today: after the merge the generator keeps no fact about a variable
that an arm assigns (D-P100 of `rux-proof.md`), and the payload names exist only inside their arm (R6). So no fact that was true only on the `Ok` path can reach the code after
the `switch`. What R7 gave and R7' takes away: "after the `switch`, the call succeeded" is no longer a property of the program. No proof used it; it was a property of the
compiler's check, not a fact in a certificate.

What is trusted does not grow: R7' is a check of `rux`, like R7, and is in no certificate (section 6).

**Is cost analysis still sound?** Yes. The cost of the `switch` is 1, plus the selector, plus the larger arm (section 5), and the statements after the `switch` are counted
once whichever arm ran. A function with `cost` cannot call `sys_*` or `res_*` itself (section 5); it can switch on a `SysResult` that a callee built. A retry needs a
loop, and every loop needs `@bound` or `cap DIVERGE`, so a retry inside a function with `cost` has a bound in the clause, and "retry until it works" is not expressible
there, which is the right answer. A `continue` or `break` out of the `Err` arm is a jump of the enclosing loop and is counted as
today. What changes for a reader of a cost clause: the bound now covers the error path that goes on, not only the path that exits, so a clause can grow by the size of the
recovery code. That is the true cost.

**Linearity does not change.** R1 to R6 stay: the result is bound, consumed once, in its block, and not stored.

### 2.4 What is built

- The parser turns the `switch` into an `if` on the sign: `if r < 0 { let e = r .. } else { let fd = r .. }`. The certificate, the kernel, `check.py` and the
  Lean checker did not change.
- A function with the result `SysResult` has the machine type `i64` and a flag. The variable has the bookkeeping of a future (`V_LIN`), with its own type and
  its own messages. The checks stop the compiler also with `--no-check`, `--dev`, `--no-kernel` and `--allow-unverified`.
- `res_open_at` writes the same node as `sys_open_at` and has the same capability and the same range obligations.
- R8 is an obligation (kind 33) and also a run-time check that ends with 63, as an `ensures` is.
- A cost clause counts the `switch` as section 5 says; the names of the two payloads count 0.

Decided while building, all on the strict side:

- R7 also refuses `return SysResult.Ok(..)` and `return r` of another `SysResult` in the `Err` arm, and a `break` or `continue` that leaves the arm.
  Under R7' (plan) these are allowed when the path read `e` first.
- A loop at the end of the `Err` arm is refused, also when it never ends by itself.
- `sys_exit` or a `noreturn` call before the `switch` is allowed (the open point of section 10).
- An entry, exported, imported, `pure`, `spec`, worker, `coro` or kernel function cannot have the result `SysResult`, and it cannot be in a function table or
  implement a trait. A generic function can (since Q9b, 2026-12-30).
- Such a function takes no `ensures`. It may have `requires`.
- A function that ends with the `switch` still needs a `return` after it, as after an `if` whose two branches return.
- No file, program or module, can declare an item (`fn`, `enum`, `struct`, `trait`, `const`, `arena` and the others) with the name `SysResult` or `res_open_at`.
  This is an exception to D-N6 of `rux-modules.md`. A name with a prefix, such as `io::res_open_at`, is another name and is allowed. No file in the tree declared one.
- The rules R1 to R7 hold across files: a module can have a function with the result `SysResult`, and the program that calls it has to match the result.

`tools/crosskernel/bridge_cost.py` reports "not bridged" and `tools/cost/interpret.py` reports "not run" for these functions.

## 3. Which calls

### 3.1 First list (2026-12-26)

| New call | Existing | `Ok` | Note |
|---|---|---|---|
| `res_open_at` | `sys_open_at` | descriptor | first (built) |
| `res_read` | `sys_read` | count, can be 0 or less than asked | first |
| `res_write` | `sys_write` | count, can be less than asked | first |
| `res_socket` | `sys_socket` | descriptor | second |
| `res_bind` | `sys_bind` | 0 | second |
| `res_connect` | `sys_connect` | 0 | second |

`sys_open_at` is the call that opens a file; there is no `sys_open`. The prefix `try_` is not used, because `try_send` and `try_recv` mean "does not wait". A program that
already declares one of these names gets an error that says so; a search of the tree for that is part of the first phase.

### 3.2 Every call that can fail, in phases (plan, 2026-12-27)

The goal of E3': every error that the operating system reports to the program comes back as a `SysResult`. The list below is every `sys_*` builtin in `rux/rux.rux`
(the table `K_S265` around line 1499 and the network names `K_S451` to `K_S463` around line 1682), read on 2026-12-27.

| Phase | Calls (`res_*` beside `sys_*`) | `Ok` | Why in this phase |
|---|---|---|---|
| Q1 | none; R7' of section 2.3.1, and constants `ENOENT`, `EINTR`, `EAGAIN`, `EEXIST`, `EACCES`, `EBADF`, `ENOSPC`, `EPIPE`, `EADDRINUSE`, `ECONNREFUSED`, `ECONNRESET`, `ETIMEDOUT`, `ENOMEM` as negative numbers, beside `AT_FDCWD` in `K_S515` | | without R7' no recovery can be written; without names a program compares with `0 - 2` as the tests do today |
| Q2 | `res_read`, `res_write`, `res_close`, `res_stat`, `res_fstat` | count, count, 0, 0, 0 | files: the most used calls; `io::write_all_buf` and `io::write_all_out` move to `res_write` as the first user |
| Q3 | `res_socket`, `res_setsockopt`, `res_bind`, `res_listen`, `res_accept`, `res_connect`, `res_getsockname` | descriptor or 0 | setting up a connection; `ECONNREFUSED` and `EADDRINUSE` are ordinary outcomes |
| Q4 | `res_sendto`, `res_recvfrom`, `res_epoll_create`, `res_epoll_ctl`, `res_epoll_wait`, `res_eventfd` | count, count, descriptor, 0, number of events, descriptor | moving data; `EAGAIN` on a non-blocking socket is the normal "not yet", so these need R7' most |
| Q5 | channel calls that return a code today (`-32`, `-11`, `rux-io.md`) and the receive of a region, whose `mmap` traps 74 today (`rux/x64.rux`, around line 2790) | as today | the codes become `Err`; an `mmap` that the OS refuses during a receive becomes `Err(ENOMEM)` instead of trap 74. Built: section 3.3 |
| Q6 | `sys_argv` | length | a missing argument is bad input, not an OS error. Built 2026-12-28 as `res_argv`: `Ok(length)`, `Err(EINVAL)` for no such argument, `Err(ERANGE)` when it does not fit |

Not moved, with the reason:

- `sys_exit`: does not return.
- `sys_clock`: with the constant clocks of `K_S515` it cannot fail on Linux; a value would add a check to every timing loop. Keep `-errno`.
- `sys_argc`: cannot fail.
- `len`, `grow`, `free`, `new` of a region: they do not call the operating system. Every region is mapped once, for its whole `max`, before `main` runs (`rux/x64.rux`,
  the loop around lines 5400 to 5417, flags `0x4022`, that is private, anonymous, no reserve). So a trap 74 from `new` or `grow` means the program asked for more than its
  own `max`: a program fault, to be refused at compile time (`crash-proof-plan.md`, P1), not an outside error.
- The start-up mappings (the runtime block, the 64 MiB stack, every region): they happen before any statement of the program, so there is no code that could receive a
  value. They stay trap 74, with a message on stderr (`crash-proof-plan.md`, P3).
- `extern` functions of C libraries (for example `unlink` in `examples/employee/employee.rux`): they return `-1` and set `errno`, which Rux cannot read. A wrapper is a
  separate design.

**Memory, honestly.** On Linux with overcommit (the default) and with the "no reserve" flag above, a mapping almost never fails. When the machine runs out of memory, the
kernel kills a process with `SIGKILL` when it touches a page. No program can turn that into a value. So "a failed `mmap` as a value" covers only the run-time mapping of
Q5, and is a small part of what can go wrong with memory. The budget of `crash-proof-plan.md` P2 (the sum of all `max` known at compile time) is the stronger tool.

**The `-errno` calls stay** (E4). Every phase keeps the same bytes for a program that uses only the old calls. Whether to refuse the old calls in new code is a later
decision, after Q4.

Each new call keeps the capability and the range obligations of the old one. A version that loses the range check of `sys_read` would be a memory safety fault, so each one has
a red test for it.

### 3.3 Channels and tasks (phase Q5, built 2026-12-28)

Chore plan C5; the recommended answers of its three questions were taken. The old calls keep their codes and their bytes.

| Call | `Ok` | `Err` |
|---|---|---|
| `res_send(ch, v)` | 0 | `EPIPE`: the channel is closed |
| `res_try_send(ch, v)` | 0 | `EPIPE`, `EAGAIN` (full) |
| `res_recv(ch)`, `res_recv(ch, r)` | 1: got an item, 0: closed and drained, like the end of a file in `res_read` | `ENOMEM`: only with a region |
| `res_try_recv(ch)`, `res_try_recv(ch, r)` | 1, 0 | `EAGAIN` (empty), `ENOMEM` |
| `res_spawn(worker, a)` | the handle for `join` | `EAGAIN`: all 64 places are in use, or the system refuses a thread |

A scalar is read with `recv_val(ch)` after `Ok(1)`. `close`, `recv_val`, `join`, `task_self` and `cpu_count` have no such form: they return no error code. Capabilities, the rule that a receive needs a send (L24 of
`rux-io.md`) and the proof of the worker's `requires` (D-P112) are those of the old calls.

**The state of the region.**

- After `Ok` of a receive the program owns the region (with length 0 after `Ok(0)`); after `Err` it is dropped, as it was before the call. So a retry needs no `drop`, and a function call in the `Err` arm needs a `new`
  first (a call is refused while a region is dropped, K_S274).
- `res_try_send` of a region is the other way round: after `Ok` the region is gone, after `Err` it is still owned with its contents and can be sent again. `res_send` moves the region away on both paths, as `send` does.
- The switch must be the statement right after a `res_recv`, `res_try_recv` or `res_try_send` of a region (`err_res_recv_next`), because the state of the region is known only in its arms. So the result cannot be
  returned to a caller (`err_res_recv_return`).
- The two arms must leave the region in the same state (the rule of every `if`), unless an arm ends the program, returns or jumps (`err_res_recv_join`, `res_recv_retry`).

**Lowering.** The receive of a region writes `ChanRecvRes` or `ChanTryRecvRes` (0x94, 0x95), which give -12 where `ChanRecv` traps 74; everything else writes the old nodes. The x86_64 code asks for the new buffer
before it gives the old one back and before it calls the runtime routine that takes the item, so on failure the channel and the region are as they were; `rux/rt/sys.S` did not change. `vfy` treats the two nodes as
`ChanRecv` (the region is owned and empty on failure, which is safe), and `rux` starts the `Err` arm with `RegionDrop`, so `vfy` refuses a use of the region there. In the same way the `Ok` arm of `res_try_send`
starts with `RegionDrop`. An arm that ends the program gets a `FailExit` that no run reaches, since `vfy` does not know that a `noreturn` function does not return.

Other backends: `tier0` runs the two nodes as `ChanRecv` and `ChanTryRecv` (a region moves with its memory there); `aarch64`, `wasm` and Windows have no channels at all.

When does a receive need memory? Only when the buffer of the region is smaller than the `max` of the channel, which happens after a `move` from a smaller region.

## 4. What the compiler catches and what it does not

| Caught at compile time | Rule |
|---|---|
| the result is not looked at | R1, R3 |
| the descriptor or count is used before the check | R4, R6: the value has no number outside the `Ok` arm |
| an arm is missing | R5 |
| the `Err` arm falls through | R7; under R7': the `Err` arm goes on without reading `e`, or is empty |
| the result is looked at twice | R2 |

These are checks of `rux`, so they hold also with `--no-kernel` and `--dev`.

Not caught:

- wrong handling: `sys_exit(0)` in the `Err` arm, or the wrong message; under R7' also a wrong recovery, and a read of `e` that decides nothing (`if e < 0 { }`);
- a short `write` or `read`: it is `Ok(n)`;
- what the machine does: a full disk, a lost connection, a signal. The type says that a failure has a place in the program, not that it is unlikely or harmless;
- a failure that no call reports, for example data lost after a `write` that succeeded;
- every use of the `-errno` calls.

### 4.1 What a contract can add

A contract can fix the exit code of an error path through a helper:

```
fn die_open(code: i64) -> noreturn
  requires code == 3
{
  sys_exit(code)
}
```

The kernel then proves `code == 3` at every call of `die_open`. Probe on 2026-12-26 with this form: a call with another value is refused (`call to die may not meet its requires`).

Limits:

- **`ensures` cannot state it.** A `noreturn` function has no return, so an `ensures` there is empty. Probe: `ensures 0 == 1` on such a function builds. Do not write one.
- The contract speaks about calls of the helper. A direct `sys_exit(0)` in an `Err` arm is not seen by it. A rule "this arm calls that helper" does not exist.
- It cannot say that an `Err` arm runs when the environment fails, or that the message is right.
- Exit codes are 0 to 63, and 63 also means a failed contract.
- Without the proof the `requires` is a run-time check.

A clause on a function, such as "every `Err` arm here ends with code 3", would be a new claim about paths. It is not proposed.

## 5. Cost

- A function with `cost` may not use `sys_*` (`cost-clauses.md` section 5), so it may not use `res_*` either. Keep that.
- It may call a function that returns a `SysResult` built with `Ok` and `Err`, and switch on it. The `switch` counts by the rule that exists: 1, plus the calls in the selector,
  plus the larger of the two arms. `SysResult.Ok(x)` is not a call and counts 0. `return` counts 1.
- R7 makes many `Err` arms end in `return` or in a `noreturn` call. The statements after the `switch` are still counted for both arms, so a clause can be larger than every run,
  as for `if` today. Under R7' an `Err` arm may fall through; the count is the same rule and now matches more runs (section 2.3.1).
- The certificate has `part alt`, as for an `if`. No new line.

## 6. Cross-checker

**Decision: the certificate needs no new line.** The `switch` on a `SysResult` lowers to an `if` on the sign of the word. The facts of the arms (`0 <= n`, `e < 0`) are the
condition of that `if`, and R8 is an ordinary obligation. So the Rux kernel, `check.py` and the Lean checker do not change.

What is trusted more: the rules R1 to R7 (and R7' when built) are checks of the compiler and are not in any certificate. No checker sees a compiler that forgets one. They are not memory safety
rules: the word under a `SysResult` is an ordinary `i64`, and a mistake there gives a missed check, as today.

Tools that read the source (`tools/crosskernel/bridge.py`, `bridge_cost.py`, `tools/cost/interpret.py`) must read the new form or report "not bridged".

No fact about the result of a call is added, such as `n <= len` for `read`. It would be a new fact that the kernel does not check (D-M17). It is decision E6.

## 7. Phases

Done: P1, P2, P3, and `res_open_at` of P4. Open: `res_read` and `res_write` of P4, P5, P6, P7. From 2026-12-27 the open part of P4 and P5 are folded into
phases Q1 to Q8 below, which come after the answers to section 9.

Every phase: the red test is committed first and its failure recorded, then the change, then the gates.

| Phase | Red test first | Accepted when |
|---|---|---|
| P0 this document and the answers to section 9 | none | approved |
| P1 the type: `Ok`, `Err` in `return`, `switch` in a function | `res_match` (exit code) does not build; `err_res_missing_arm` and `err_res_else` give another message; `err_res_ok_negative` has no obligation | both arms run with the right payload; a missing arm is refused by `rux`; R8 is proved or refused; a program without the type gives the same bytes |
| P2 linearity, R1 to R4 | one `err_res_*` test per row: dropped, never switched, switched twice, switched in an inner block, `return` before, `break` before, compared, stored | each is refused with its own message |
| P3 the `Err` arm, R7 | `err_res_arm_falls`, `err_res_arm_one_path`, and the accepted forms `res_arm_exit`, `res_arm_noreturn`, `res_arm_return` | refusals and acceptances as named |
| P4 `res_open_at`, `res_read`, `res_write` | run tests for success and for a missing file; `err_res_read_range` (range past the region) | same results as the `-errno` calls; the range is refused |
| P5 `res_socket`, `res_bind`, `res_connect` | run tests with a loopback address and a refused connection; a range test for the address | the same |
| P6 cost cases, the exit helper, the guide | `res/ok_cost`, `res/small_cost`, `res/wrong_exit_code` | accepted, refused, refused |
| P7 optional: use the type in `examples/employee` where an error always ends the program | `check_employee` with a test of the exit code of each error path | counts unchanged |

Phases of the revision (plan, 2026-12-27). Same rule: red test first, its failure recorded, then the change, then the gates of section 8.

| Phase | Red test first | Accepted when |
|---|---|---|
| Q1 R7' and the errno constants | the six tests of the table in 2.3.1 that flip become run tests and fail to build; new `res_arm_recover` (missing file, then create it), `res_arm_retry` (a function that returns `Err(EINTR)` twice, then `Ok`), `err_res_arm_copy` (`let x = e` and nothing else) | the six build and give their exit code; the five that stay refused give the new message; `err_res_arm_copy` refused; a program without `SysResult` gives the same bytes |
| Q2 `res_read`, `res_write`, `res_close`, `res_stat`, `res_fstat`; `io::write_all_*` on `res_write` | run tests for success, end of file, a closed descriptor (`EBADF`); `err_res_read_range`, `err_res_write_range` | same results as the `-errno` calls; the ranges are refused; `stdlib/io.rux` users give the same output |
| Q3 socket set-up calls | loopback: bind, listen, connect, accept; a refused connection gives `Err(ECONNREFUSED)` and the program goes on; a range test for each address | the same |
| Q4 data and event calls | a non-blocking `recvfrom` that gets `EAGAIN` and tries again after `epoll_wait`; range tests | the program does not exit on `EAGAIN` |
| Q5 channel codes and the receive of a region | `res_chan`, `res_chan_region`, `res_recv_retry`, `res_spawn_full`; `enomem_recv` under `ulimit -v` | built 2026-12-28 (section 3.3) |
| Q6 `sys_argv` | `res_argv`, `tests/crash/c71_res_argv_range` | built 2026-12-28 |
| Q7 optional: a result with a payload other than `i64` | see section 9, E8 | |
| Q8 optional: a short form that passes the error on | see section 9, E9 | |
| Q9 allocation errors as values and `try` | section 12.3 | section 12.3 |

P7 grows: `open_file` of `examples/employee` with the command `add` recovers from a missing file with `res_open_at` under R7', which is the case that section 2.3 named.

## 8. Gates

The list of C.3 in `crosskernel-and-cost.md`, plus the three gates of the certificates and of cost:

bootstrap (stage 2 equals stage 3), `tests/attack/run.sh`, `tests/attack_div/run.sh`, `check_proof`, `check_vfy`, `check_x64`, `check_cli`, `check_m7`, `rul test rux/tests/rux`,
`check_modules`, `check_employee`, `check_employee_rules`, `check_arena`, `check_arena_grow`, `check_oblig_cache`, `check_ruxc_src`, `check_jumps`, `check_summary`,
`check_rux_comments`, `check_tier0`, `check_wasm`, `tests/shared/run.sh`, `check_cost`, `check_crosskernel`, `tools/crosskernel/check_lean`.

The counts in C.3 are older than the tree. The baseline at the start of P1 is to be run. No gate was run for this document. New tests raise the counts of `rul test rux/tests/rux` and
`check_cost` by the number of new files (to be run). No old expected output may change without a written reason. New messages are added to `rux-diagnostics.md`.

## 9. Decisions for the user

| # | Question | Recommendation | If not |
|---|---|---|---|
| E1 | Name of the type. `Result` is the generic struct of `stdlib/zig/result.rux` | `SysResult`, members `Ok` and `Err` | `Result` needs the library type renamed, with its tests |
| E2 | One word, not a union value | Yes | union values as locals and results first, a much larger work (not estimated) |
| E3 | R7: the `Err` arm must leave | **Decided 2026-12-27 by the owner: no**, an error from outside the program must not end it. **R7' (2.3.1) chosen by the owner the same day**: recovery is allowed, silence is not | |
| E3'a | What counts as reading `e` | **Decided 2026-12-27 by the owner:** `e` in a condition, a call argument or a `return` value (section 2.3.1, point 4) | a weaker rule (any mention) lets `let x = e` stand for a check |
| E3'b | Is `let x = e` a read | **Decided 2026-12-27 by the owner:** no in Q1: refuse it as a read (`err_res_arm_copy`); following the copy can come later if real code needs it | following copies makes the walk of `rux` track names, more code in the check |
| E3'c | How to ignore every error on purpose | **Decided 2026-12-27 by the owner:** a library function `io::ignore(e)` with `requires e < 0` and an empty body; no new keyword | a keyword such as `ignore e` is clearer to a reader but is a language change |
| E4 | Keep the `-errno` calls | Yes, during a transition | every program that calls them changes |
| E5 | Exhaustive `switch` is a compile error for `SysResult` | Yes. Whether union `switch` should also get it (D-D5) is a separate task | the proof alone refuses, and `--allow-unverified` builds |
| E6 | Facts such as `n <= len` after `res_read` | No in this plan; decide after P4, with a list of the facts and a test for each | the program writes the guard |
| E7 | The exit code of an error path | Use the `requires` helper of 4.1; no new clause | a new claim over paths needs a design |
| E8 | A result with a payload other than `i64` (a struct, a slice, a parsed value) | **Decided 2026-12-27 by the owner:** not now. (a) Today: the function writes the payload into a region of the caller and returns `SysResult.Ok(len)`; this needs no change. (b) Later, only after union values can be locals and results (`rux-data-types-plan.md`, D-D5, D-D8, D-D20): a generic `Res<T>` enum value. (c) Error details: keep the error a negative number; errno uses `-1` to `-4095`, so a program's own codes go below `-4096` by convention, and longer details (a message, a position) go into a region | (b) now means union locals and a proof of the tag first, much larger than all of Q1 to Q4; (c) a typed error needs a second type parameter |
| E9 | A short form that passes the error on, such as `let fd = res_open_at(..)?` | **Decided 2026-12-27 by the owner:** not now; decide after Q2. It is only `switch` with `Err(e) => { return SysResult.Err(e) }`, so linearity, proof and cost do not change (it lowers to the same `if`). Allow it only in a function whose result is `SysResult`, with no conversion of the error. Count first, in `stdlib` and `examples` after Q2, how many `Err` arms only pass the error on; add `?` if that is most of them | with R7 it was the only legal way to go on besides exit, so the case for it was stronger; with R7' a written arm is the place where recovery is decided, and `?` hides that a path exists |

## 10. Not checked

- The probes used the tools in `rux/build` of 2026-12-26: the missing arm, the `SysResult`-like return of a union, the two `noreturn` contracts. No other behavior was run.
- The claim that the six calls never return a negative success value rests on the meaning of these calls, not on a test.
- Windows, macOS, aarch64 and wasm: how each backend gives `-errno` for these calls was not checked.
- The interpreter `tier0` and the new calls were not looked at.
- The effort of each phase was not estimated.
- Revision of 2026-12-27: R7' is not built. The table of tests that change under R7' (section 2.3.1) comes from reading the tests and the walk in `rux/rux.rux`, not from
  a run. The claims about region mappings (section 3.2) come from reading `rux/x64.rux` (Linux x86-64 path); the other backends were not read. `rux/bootstrap.sh` was
  run from the seeds at `db7227f5` (stage 2 equals stage 3) for the probes of `crash-proof-plan.md`.

## 11. Changes

- 2026-12-27: E3 replaced by E3' (owner's decision): R7' in 2.3.1, every call in phases Q1 to Q8 (3.2, 7), questions E3'a to E3'c, E8, E9 (9). Built behavior on
  `develop` is unchanged.
- 2026-12-27: the owner chose R7'.
- 2026-12-27 (built, branch `claude/master-plan-issues`): R7' replaces R7 in `rux` (`rx/parse2.rux`, `sr_walk`): a path of the `Err` arm that goes on must
  read `e` first (in a condition, as an argument of a call, in a return); a loop inside the arm counts the paths that leave it by `break`. Q1: the constants
  `ENOENT` -2, `EINTR` -4, `EBADF` -9, `EAGAIN` -11, `ENOMEM` -12, `EACCES` -13, `EEXIST` -17, `ENOSPC` -28, `EPIPE` -32, `EADDRINUSE` -98, `ECONNRESET` -104,
  `ETIMEDOUT` -110, `ECONNREFUSED` -111 (Linux x86-64 numbers) are in the prelude beside `AT_FDCWD`. The six tests of the table in 2.3.1 are run tests now
  (`res_arm_break`, `res_arm_continue`, `res_arm_early`, `res_arm_else_path`, `res_arm_break_if` (was `err_res_arm_loop`; `res_arm_loop` was taken),
  `res_arm_one_path`); they open a file that is missing so that the `Err` arm runs, and `res_arm_continue` counts its rounds so that it ends. The five that stay
  refused have the new messages; new: `res_arm_recover`, `res_arm_retry`, `err_res_arm_copy`. Q2: `res_read`, `res_write`, `res_close`, `res_stat`, `res_fstat`
  lower to the same nodes as the `sys_*` calls, with the same capability and range obligations (`res_file_calls`: a write, then `EBADF` and `ENOENT`, each read and
  the program goes on; `tests/crash/c71_res_read_range`, `c71_res_write_range`: the ranges are refused). `io::write_all_buf` and `io::write_all_out` use
  `res_write` (same results: stop on `EINTR`, the error otherwise, -5 when the kernel takes no byte). Not run: a read that hits the end of the file (`Ok(0)`).
- 2026-12-27: the owner took the recommendations of E3'a to E3'c, E8 and E9: a read of `e` as in 2.3.1 point 4; `let x = e` is not a read; a deliberate ignore
  is `io::ignore(e)`; no payload other than `i64` now (the payload goes into a region of the caller; `Res<T>` waits for union values as locals); `?` is decided
  after Q2 by counting the `Err` arms that only pass the error on.
- 2026-12-28 (plan, not built): section 12, phase Q9: the owner asked for Zig-style error handling with `try` on arena calls. E9 is answered by that request; E10 to E15 are open.
- 2026-12-28: Q3 and Q4 are built (chore plan C4). The 13 network calls have one table in the compiler, `K_NET` in `rux/rx/gen3.rux`: `res_X` writes the node of `sys_X`, with the same capability, the
  same forms (`res_accept` with 2 or 4 arguments, `res_sendto` and `res_recvfrom` with 4 or 7) and the same range obligations. The 13 names belong to the language, as `res_open_at` does. Tests: `res_net_setup` (a
  refused connection gives `ECONNREFUSED`, the program then listens and connects), `res_net_data` (`EAGAIN`, then `res_epoll_wait` and the read), `err_res_net_dropped`, `err_res_name_net`, and
  `tests/crash/c71_res_{bind,connect,getsockname,accept,sendto,sendto_addr,recvfrom,epoll_wait}_range`. Not run: a socket over a real network. Found with it: `vfy` kept the address
  region of `SysSendTo` and `SysRecvFrom` in the word that holds the type of local 1 (`G_PADDR` in `rux/vf/defs.rux`), so a program with two variables was refused, and a wrong `.rul` file could change a type; it has a word of its own now (`net_two_locals`).

- 2026-12-28: Q5 is built (chore plan C5), section 3.3. Tests: `res_chan`, `res_chan_region`, `res_recv_retry`, `res_spawn_full`, `err_res_chan_dropped`, `err_res_name_chan`, `err_res_recv_{read_err,join,next,return,stale_len}`,
  `tests/crash/{c63_worker_res_spawn,s74_worker_res_spawned}`, `tests/traps/enomem_recv` in `check_traps.sh` (`ulimit -v`: `Err(ENOMEM)`, then the item is received into another region), and four images in
  `golden/vfy/mutants/rux/recvres_*` that `vfy` must refuse.
- 2026-12-28: Q6 is built (chore plan C6). `res_argv(i, r, off, max)` writes the node of `sys_argv`, with its capability and its range obligation; `sys_argv` stays, as every `-errno` call does (E4). A missing or
  too long argument comes from outside the program, so the owner's rule of 2026-12-27 (such an error is a value that the program handles) decides that the form exists; the two errors are those that `sys_argv`
  has today. New constants in the prelude: `EINVAL` -22 and `ERANGE` -34.

## 12. Allocation errors as values, and `try` (phase Q9, planned 2026-12-28)

Asked by the owner on 2026-12-28: handle errors as Zig does, for example `try` on an arena call. Errors stay values; there is no exception and no `catch`. In this section `try` means what Zig's `try` and Rust's `?` mean: if the value is an error, return it to the caller; otherwise give the success value. This is decision E9 of section 9, now asked for by the owner; item N5 of `master-plan.md`.

### 12.1 State today (read on `develop` 2b9af35)

Name change planned by N7 (`arena-arrow-lanes.md`, decided 2026-12-28): the keyword `region` becomes `arena`, and the string library `Arena<T>` of `stdlib/rux/arena.rux` is renamed (proposed `TextPool<T>`). In this section `arena::push` and "the arena" mean that string library; after the rename they read `textpool::push`. The rename comes before Q9a in the roadmap (`roadmap.md` section 9).

| Where memory can run out | What happens today | Class (`crash-proof-plan.md` 1.1) |
|---|---|---|
| `new(r, n)`, `grow(r, n)` on a region | proved at compile time against the region's `max` (D-P105); not proved is a compile error | A, closed |
| `mmap` of the regions at start | trap 74 before `main`; with `MAP_NORESERVE` it almost never fails | C |
| receive of a region over a channel | `recv`, `try_recv`: its `mmap` traps 74; `res_recv`, `res_try_recv`: `Err(ENOMEM)` (Q5, section 3.3) | B, closed for the `res_` calls |
| `arena::push`, `copy`, `reserve` (`stdlib/rux/arena.rux`) | return -1 and change nothing (D-A13 of `rux-allocator.md`); the caller may ignore it | B, not forced |
| `bytes::push`, `push_int`, `push_word` (`stdlib/zig/bytes.rux`, 4096 bytes) | `push` on a full buffer returns 0 and **drops the byte without a word**; `at` out of range calls `std::panic()` (exit 70) | B, silent data loss |
| `deque::push_back`, `push_front` (`stdlib/zig/deque.rux`) | return a code | B, not forced |

Counted with `grep` on the whole tree (`*.rux`): `arena::push`/`copy` 56 calls, 24 of them a bare statement that drops the result; `deque::push*` 18 calls, 16 bare; `bytes::push*` 804 calls, 798 bare (most in `rux/tests/rux` and `stdlib/zig`). The count that E9 asked for after Q2: in `stdlib`, `examples` and `packages` there are 2 `Err` arms (both in `stdlib/io.rux`) and none of them only passes the error on; in the whole tree 44 arms, none a plain pass-through on the next line. So the count alone does not decide E9; the reason to add `try` now is the owner's request and the allocation calls that move to results below.

### 12.2 Proposal

**T1. Allocation calls return a result.** `arena::push`, `copy`, `reserve`, `deque::push_back`, `push_front` and `bytes::push*` return `SysResult`: `Ok(n)` with the new length (or row), `Err(ENOMEM)` (-12, already in the prelude since Q1) when the store is full. Nothing changes in the store on `Err`, as D-A13 says today. R1 to R8 hold for them as for a system call: a bare call that drops the result is a compile error (R1), and the `Err` arm must exit, return the error or read `e` (R7'). The one-word representation (E2) stays, so no new opcode and no change of the ISA; E8 holds: the payload is `i64`, a new `Text` handle is still written into the caller's slot.

**T2. `try`.** `let n = try arena::push(pool, name, c)` means exactly

```
let r = arena::push(pool, name, c)
switch r {
  SysResult.Ok(v) => { n = v }
  SysResult.Err(e) => { return SysResult.Err(e) }
}
```

Rules:

| # | Rule | Reason |
|---|---|---|
| T2a | `try` is allowed only in a function whose result is `SysResult` | the error must have somewhere to go; E9 already said this |
| T2b | not in `entry fn main` or a `worker fn` (they return `i64`) | the error would have to become an exit code, and "end the program" must be written by the program (R7', `crash-proof-plan.md` 4) |
| T2c | `try` takes a call that returns `SysResult` and stands as `let x = try f(..)`, `try f(..)` as a statement (the `Ok` value dropped on purpose), or `return try f(..)` | linearity (R1 to R3) is met by construction |
| T2d | no conversion of the error in the first version: the `Err` code goes up unchanged | a mapping form (Zig's `catch |e| ..`, Rust's `map_err`) is a `switch` today |
| T2e | at a `try`, no linear value (`linear struct`, an unconsumed `SysResult`, a `Future`) may still be live in the function | the early return would drop it. This is the place where Zig needs `errdefer` |

**T3. Cleanup on the error path (`errdefer`).** Not in the first version. T2e makes the problem a compile error instead of a leak: a function that holds a `Text` it must give back, then calls `try`, is refused and must write the `switch` and the cleanup by hand. Count those refusals during the migration (T5); if they are frequent, design `errdefer` then, as a block that the lowering copies into the `Err` path of every later `try` of the same block.

**T4. Errors that can be proved impossible need no result.** Zig has `ensureTotalCapacity` followed by `appendAssumeCapacity`; Rux can prove the second instead of assuming it. Beside each fallible call, a form with a `requires` on the free space and a plain result:

```
fn push_fit(q: Bytes<u8>, c: u8) -> i64 requires q.len < 4096
let r = try bytes::reserve(q, 3)    # one fallible call
bytes::push_fit(q, 1)               # then calls that are proved to fit
```

The caller proves the room (with a guard, or from the `ensures` of `reserve`), so no `try` is needed after the first. Regions already work this way (D-P105). Limit found while writing this: a fact about a field is lost after a call (D-D68), so a chain of `push_fit` needs an `ensures` on `q.len` that survives the call, or the length kept in a `let`. The red test for T4 checks this first; if it cannot be proved without `old(x)` (not in v1, D-P5), T4 starts with one `push_fit` per guard.

**T5. Lowering, proof and cost.**
- `try` lowers in `rux` to the `if r < 0 { return r }` that the `switch` above becomes today (E9's note). No new node kind, no change in `vfy`, the backends or the `.rl` format.
- Proof kernel: it sees an ordinary `If` and `Return`. R8's goal `x < 0` for the `return SysResult.Err(e)` is met by the branch condition, and after the `try` the fact `n >= 0` (the `Ok` payload) is known to the generator, as in the `Ok` arm today. Nothing changes in the kernel, `check.py` or Lean.
- Cost: one compare and one branch per `try`; upper bounds (`cost <=`) count them as any `if`. A `try` is an early exit, so a function with `try` and a `cost_min` has a data-dependent exit: its lower bound needs T6 (`cost-t6.md`) or holds only for the `Ok` path; the checker refuses `cost_min` with `try` until T6.

**T6. Channel receive of a region (Q5).** With T1 and T2 in place, Q5 becomes: `res_recv_region(ch, r)` returns `Err(ENOMEM)` when the `mmap` of the received region fails, instead of trap 74, and callers use `try` or a `switch`. Built without `try` on 2026-12-28 under the name `res_recv` (section 3.3): the item stays in the channel and the sender does not learn of the failure.

### 12.3 Steps, red tests first

| Step | Change | Red tests first | Gate |
|---|---|---|---|
| Q9a | `try` in `rux` (T2) | `try_pass_up` (f returns `Err(ENOMEM)`, g uses `try`, h reads the code and exits 5); `try_ok_fact` (after `let n = try f()`, `n` used where `n >= 0` is needed, accepted); `err_try_in_i64_fn`; `err_try_in_main`; `err_try_not_result` (`try` on an `i64` call); `err_try_linear_live` (a `linear struct` live at the `try`) | the tests pass; a program without `try` gives the same `.rl` bytes as before; `try` and the hand-written `switch` give the same `.rl` bytes |
| Q9b | arena calls return `SysResult` (T1), callers migrated | `arena_full_res` (the 1025th block gives `Err(ENOMEM)`, the program calls `compact`, tries again and goes on); `err_arena_push_dropped` (a bare `arena::push`) | every program, test and example gives the same stdout, stderr and exit code as before the change (byte for byte); `check_arena`, `check_arena_grow`, the Lean model of the arena unchanged (the store does not change on `Err`, as before) |
| Q9c | `deque` and `bytes` (T1, T4) | `bytes_full_res` (the 4097th byte gives `Err(ENOMEM)`, not a silent drop); `bytes_push_fit` (proved room, no result); `err_bytes_push_fit_unproved` | as Q9b. For the 798 bare `bytes::push` calls, a mechanical rewrite in `rul rewrite` (as `--add-mut` did): a call inside a function that already returns `SysResult` gets `try`; any other gets a `switch` that exits with the old behaviour written out, or `push_fit` where the room is provable; each kind counted and reported |
| (state) | Q9a, Q9b and Q9c are built (`try`; `strpool::push`, `copy`; the `deque` and `bytes` push calls, 2027-01-01). For `bytes` the owner chose to keep the old behaviour under a second name: `put`, `put_int`, `put_word` drop what does not fit, as `strpool::put` does, and the existing calls use them; `push`, `push_int`, `push_word` give `SysResult` and `push_fit` takes a proved room | | |
| Q9d | Q5 with `try` (T6) | DECIDED and built 2027-01-02: `try` works on `res_send`, `res_try_send`, `res_recv` of a number and on the send of an arena (on `Err` the arena is still owned). A receive of an arena leaves it dropped on `Err`, and a function may not return with a dropped arena, so `try` there is refused (`err_try_recv_arena`, `try_send_arena`) | |

Seed: the compiler's own sources (`rux/*.rux`) use `arena`; if Q9b changes calls in them, the seed must read `try` first (step 4 of "Editing a tool" in `rux-guide.md`), as for `mut`.

### 12.4 Decisions for the owner

| # | Question | Options | Recommendation |
|---|---|---|---|
| E10 | Syntax | (a) `try f(..)` as in Zig; (b) `f(..)?` as in Rust | (a): the owner asked for Zig's form, and a keyword at the start of the line is easy to see and to search |
| E11 | Error codes | (a) negative numbers: errno, and a program's own codes below -4096 (E8 c); (b) named error sets as in Zig (`error{OutOfMemory, NotFound}`), checked by the compiler | (a) now. The set of possible errors of a function can already be stated and proved as an `ensures` (`result >= 0 || result == ENOMEM || result == ENOENT`); a short form for that `ensures` can come later |
| E12 | One type for system calls and allocation | (a) use `SysResult` for both; (b) a second built-in type with the same rules; (c) rename `SysResult` to a general name | (a): no new mechanism; the name is a little wrong for an arena. (c) can follow at any time with a rename |
| E13 | `errdefer` | (a) not now, T2e refuses the case; (b) design it now | (a), and count the refusals during Q9b and Q9c |
| E14 | Proved-fit forms (T4) | (a) add `push_fit` and the like beside the fallible calls; (b) results only | (a): a store whose size the program proves needs no error path, as regions today |
| E15 | `try` in `main` | (a) refused (T2b); (b) allowed, an error ends the program with an exit code | (a): ending the program on an error is a decision the program writes down |
