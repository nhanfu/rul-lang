# Plan: errors of system calls as values that must be handled

Status: P1, P2, P3 and `res_open_at` of P4 are built (section 2.4). The rest is a plan. Written 2026-12-26 at head `256165fa`; section 1 describes the state at that commit.

Files read: `docs/rul_isa_card_v1.md` (sections 4 to 6 and the shared library note), `docs/rul_spec_v1.md` (by search), `selfhost/design/rux-io.md`, `rux-types.md`,
`rux-data-types-plan.md`, `highlevel.md` (parts), `rux-proof.md` (D-M16, D-P65 notes, D-P86 to D-P102, parts), `cost-coverage.md`, `cost-clauses.md`, `cost-format.md`,
`crosskernel-and-cost.md`, `rux-diagnostics.md` (part), `stdlib/zig/result.rux`, `stdlib/zig/option.rux`, `examples/employee/employee.rux`, `selfhost/rux.rux` (the union switch check,
the future checks, the message table, by search), `selfhost/build/rulc` (the script), `selfhost/tests/rux/enum_payload_match.rux`, `enum_bad_arm.rux`.

## 0. Summary

| Item | State today | Plan |
|---|---|---|
| failed system call | a negative `i64` (`-errno`), checked by hand or not at all | a value of a linear type `SysResult` with `Ok(i64)` and `Err(i64)` |
| forgotten check | builds | compile error |
| missing arm | refused by the proof only | compile error in `rux` |
| wrong handling of `Err` | builds | still builds; a `requires` on an exit helper can fix the exit code |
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

There are no exceptions. Searched with `git grep` for `exception`, `catch`, `throw`, `catchable`, `unwind` in `selfhost/design`, `docs/rul_spec_v1.md`, `docs/rul_isa_card_v1.md` and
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
- A value of such an enum exists only as an element of a region `region R: NAME slot S len N` (U2). It cannot be a local, a parameter or a result. `fn f() -> Res` is refused
  with `unknown type` (probe).
- Payload names are readable only inside their arm.
- A `switch` without `else` that misses a member: `rux` itself accepts it; the proof refuses it (`the cases leave a gap and there is no else`), and `rulc --allow-unverified`
  builds it, and the run takes no arm (probe: exit code 5, the value from before the `switch`). D-D5 asks for a compile error.
- A region starts with zeros, so an element that was never written reads as the first member. With `Ok` first it would read as `Ok(0)`.

## 2. Proposal

### 2.0 Decisions taken (recorded by the lead; the user delegated them)

- E1: the type is named `SysResult`. `Result` stays the generic struct of `stdlib/zig/result.rux`.
- E2: a `SysResult` is stored as one integer, the word that the system call returns, not as a region.
- E3: the `Err` arm must exit or return the error to its caller.
- E4: the `-errno` functions stay.
- E5: a missing arm is a compile error.
- There is no propagation shorthand (no `?`).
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
| R7 | Every path of the `Err` arm ends with `sys_exit`, a call of a `noreturn` function, or `return SysResult.Err(x)` | new |
| R8 | `return SysResult.Ok(x)` must prove `0 <= x`; `return SysResult.Err(x)` must prove `x < 0` | ordinary obligations |

No short form that passes an error on (no `?`), as in D-D8.

**The cost of R7.** A program cannot go on after an error. `open_file` of the employee example goes on when the file is missing and the command is `add`, and a loop that
repeats a call after `EINTR` or `EAGAIN` is the same case. Such code keeps the `-errno` call (decision E3). The other choice, any code in the `Err` arm, lets an empty arm
pass, which is the forgotten check again with more words.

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
- A loop at the end of the `Err` arm is refused, also when it never ends by itself.
- `sys_exit` or a `noreturn` call before the `switch` is allowed (the open point of section 10).
- An entry, exported, imported, `pure`, `spec`, worker, `coro`, kernel or generic function cannot have the result `SysResult`, and it cannot be in a function table or
  implement a trait.
- Such a function takes no `ensures`. It may have `requires`.
- A function that ends with the `switch` still needs a `return` after it, as after an `if` whose two branches return.
- No file, program or module, can declare an item (`fn`, `enum`, `struct`, `trait`, `const`, `region` and the others) with the name `SysResult` or `res_open_at`.
  This is an exception to D-N6 of `rux-modules.md`. A name with a prefix, such as `io::res_open_at`, is another name and is allowed. No file in the tree declared one.
- The rules R1 to R7 hold across files: a module can have a function with the result `SysResult`, and the program that calls it has to match the result.

`crosskernel/bridge_cost.py` reports "not bridged" and `cost/interpret.py` reports "not run" for these functions.

## 3. Which calls

| New call | Existing | `Ok` | Note |
|---|---|---|---|
| `res_open_at` | `sys_open_at` | descriptor | first |
| `res_read` | `sys_read` | count, can be 0 or less than asked | first |
| `res_write` | `sys_write` | count, can be less than asked | first |
| `res_socket` | `sys_socket` | descriptor | second |
| `res_bind` | `sys_bind` | 0 | second |
| `res_connect` | `sys_connect` | 0 | second |

`sys_open_at` is the call that opens a file; there is no `sys_open`. The prefix `try_` is not used, because `try_send` and `try_recv` mean "does not wait". A program that
already declares one of these names gets an error that says so; a search of the tree for that is part of the first phase.

Later, not designed here: `listen`, `accept`, `fstat`, `stat`, `argv`, `sendto`, `recvfrom`, the epoll calls, channel calls.

**The `-errno` calls stay.** Recommendation: keep both during a transition, with the same compiled bytes for every program that uses only the old ones. Removing the old calls
changes many tests and golden files and is a separate decision.

Each new call keeps the capability and the range obligations of the old one. A version that loses the range check of `sys_read` would be a memory safety fault, so each one has
a red test for it.

## 4. What the compiler catches and what it does not

| Caught at compile time | Rule |
|---|---|
| the result is not looked at | R1, R3 |
| the descriptor or count is used before the check | R4, R6: the value has no number outside the `Ok` arm |
| an arm is missing | R5 |
| the `Err` arm falls through | R7 |
| the result is looked at twice | R2 |

These are checks of `rux`, so they hold also with `--no-kernel` and `--dev`.

Not caught:

- wrong handling: `sys_exit(0)` in the `Err` arm, or the wrong message;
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
  as for `if` today.
- The certificate has `part alt`, as for an `if`. No new line.

## 6. Cross-checker

**Decision: the certificate needs no new line.** The `switch` on a `SysResult` lowers to an `if` on the sign of the word. The facts of the arms (`0 <= n`, `e < 0`) are the
condition of that `if`, and R8 is an ordinary obligation. So the Rux kernel, `check.py` and the Lean checker do not change.

What is trusted more: the rules R1 to R7 are checks of the compiler and are not in any certificate. No checker sees a compiler that forgets one. They are not memory safety
rules: the word under a `SysResult` is an ordinary `i64`, and a mistake there gives a missed check, as today.

Tools that read the source (`crosskernel/bridge.py`, `bridge_cost.py`, `cost/interpret.py`) must read the new form or report "not bridged".

No fact about the result of a call is added, such as `n <= len` for `read`. It would be a new fact that the kernel does not check (D-M17). It is decision E6.

## 7. Phases

Done: P1, P2, P3, and `res_open_at` of P4. Open: `res_read` and `res_write` of P4, P5, P6, P7.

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

## 8. Gates

The list of C.3 in `crosskernel-and-cost.md`, plus the three gates of the certificates and of cost:

bootstrap (stage 2 equals stage 3), `tests/attack/run.sh`, `tests/attack_div/run.sh`, `check_proof`, `check_vfy`, `check_x64`, `check_cli`, `check_m7`, `check_rux`,
`check_modules`, `check_employee`, `check_employee_rules`, `check_arena`, `check_arena_grow`, `check_oblig_cache`, `check_rulc_src`, `check_jumps`, `check_summary`,
`check_rux_comments`, `check_tier0`, `check_wasm`, `tests/shared/run.sh`, `check_cost`, `check_crosskernel`, `crosskernel/check_lean`.

The counts in C.3 are older than the tree. The baseline at the start of P1 is to be run. No gate was run for this document. New tests raise the counts of `check_rux` and
`check_cost` by the number of new files (to be run). No old expected output may change without a written reason. New messages are added to `rux-diagnostics.md`.

## 9. Decisions for the user

| # | Question | Recommendation | If not |
|---|---|---|---|
| E1 | Name of the type. `Result` is the generic struct of `stdlib/zig/result.rux` | `SysResult`, members `Ok` and `Err` | `Result` needs the library type renamed, with its tests |
| E2 | One word, not a union value | Yes | union values as locals and results first, a much larger work (not estimated) |
| E3 | R7: the `Err` arm must leave | Yes in the first version; code that goes on keeps the `-errno` call | a free arm; then an empty arm passes |
| E4 | Keep the `-errno` calls | Yes, during a transition | every program that calls them changes |
| E5 | Exhaustive `switch` is a compile error for `SysResult` | Yes. Whether union `switch` should also get it (D-D5) is a separate task | the proof alone refuses, and `--allow-unverified` builds |
| E6 | Facts such as `n <= len` after `res_read` | No in this plan; decide after P4, with a list of the facts and a test for each | the program writes the guard |
| E7 | The exit code of an error path | Use the `requires` helper of 4.1; no new clause | a new claim over paths needs a design |

## 10. Not checked

- The probes used the tools in `selfhost/build` of 2026-12-26: the missing arm, the `SysResult`-like return of a union, the two `noreturn` contracts. No other behavior was run.
- The claim that the six calls never return a negative success value rests on the meaning of these calls, not on a test.
- Windows, macOS, aarch64 and wasm: how each backend gives `-errno` for these calls was not checked.
- The interpreter `tier0` and the new calls were not looked at.
- The effort of each phase was not estimated.
