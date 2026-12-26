# Plan: the cost cases that are missing or weak

Status: done, steps S1 to S5, with the decisions U1 to U10 as recommended. The text below is the plan as it was written; the result is in `cost-clauses.md` and in D-P99 to D-P102 of `rux-proof.md`.
Written 2026-12-26 at head `318fbc49`. No compiler, checker, test or example file was changed for it. Background: `crosskernel-and-cost.md` (Part B and the decisions),
`cost-format.md` (the certificate), `cost-clauses.md` (the language), `crosskernel-lean.md` (the Lean checker).

The proof kernel `selfhost/proof/oblig.rux` stays frozen. Nothing below asks to change it.

## 0. Summary

### 0.1 State today

| Item | Value |
|---|---|
| `selfhost/cost/cases.txt` | 111 rows. `test_programs.py` reports 114 programs (111 rows and 3 export programs) |
| `selfhost/check_cost.sh` | run for this plan: 8 parts pass, 0 fail |
| bridge and counting | `cost bounds: programs=31 bridged=40 counted=40` |
| `check_lean.sh` | not run for this plan |

### 0.2 What the checks for this plan found

The probes were small programs in a temporary folder outside the repository, built with `selfhost/build`.

| # | Finding | Gap |
|---|---|---|
| F1 | `ensures result == 0 && x > 100.0` with `x: f64` is built as proved, the kernel says `proved 2`, and `f(0.5)` stops with exit code 63. No NaN is needed | 4 |
| F2 | The language computes `x <= x` and `x >= x` as true for NaN, in a body and in a contract check. So a NaN case of F1 written with `<=` does not even stop | 4 |
| F3 | With `continue` in place of `else`, binary search with `0 <= lo && lo <= hi && hi <= n` is proved, and `cost 124` with `@bound(20)` only is accepted; `cost 123` is refused | 2 |
| F4 | An invariant with `s * math::pow2(q) <= n` is already refused on entry, before any iteration | 2 |
| F5 | `ilog2(0)` is an unknown integer for the kernel. So a clause with `ilog2(n)` and `requires 0 <= n` cannot be shown, whatever the generator does | 2 |
| F6 | A function with `cost` may not use `switch`. `interpret.py` and `bridge_cost.py` do not read `switch` or `enum` | 6 |
| F7 | A call through a function table is outside the proof even without a cost clause (`the proof slice does not support this expression`) | 1 |
| F8 | Five clauses on `examples/employee/staff/field.rux` are accepted, each is refused with 1 less, and the program bytes do not change | 3 |
| F9 | The certificates of the hand-written cost cases are not inputs of the Lean comparison. `cost_mutants.py` gives it examples, edge blocks, random programs and mutants only | all |
| F10 | In every accepted case with a cost clause, except `get` in `loop/ok_total_loose` (loose on purpose), the clause minus 1 is refused; so is every `iterations` bound minus 1. The ghost cases were not probed | 7 |

### 0.3 New cases

| Gap | New cases | Rows of `cases.txt` | New certificate rule | Lean rule |
|---|---|---|---|---|
| 1 function tables | 2 | 2 | none | none |
| 2 binary search | 14 | 14 | none, if decision U3 is taken as recommended | none, the same condition |
| 3 real program | 6 | 6 | none | none |
| 4 `f64` | 10 | 4 now, 6 after a fix | none | none |
| 5 aarch64 and wasm | 0 programs, 1 new part of the gate | 0 | none | none |
| 6 branches and `switch` | 16 | 16 | none | none |
| 7 boundaries | 20 | 20 | none | none |
| total | 68 | 62 now, 68 after the `f64` fix | | |
| lower bounds and sorting (section "Lower bounds and sorting" at the end; a later plan, not in the total above) | 41 | 41, none written yet | new `costmin` block | new rules and a theorem |

`cases.txt` would grow from 111 to 173 rows, and to 179 after the `f64` fix.

### 0.4 Rules that hold for every new case

- A row with a number is an accepted program. `test_programs.py` then asks: the build works, the run gives the number, the Rux kernel and `check.py` accept, the bytes are the same without the
  ghost clauses, and `--no-kernel`, `--dev`, `--shared` are refused. `test_bounds.py` also bridges it, counts its steps and removes statements one by one.
- A row with a message is a refused program. When the message begins with `error: `, the Rux kernel and `check.py` must both refuse the certificate. Other messages come from the generator: there
  is no certificate, so only the compiler decides.
- Red test first (C.2 of `crosskernel-and-cost.md`). A case that already passes today is committed as such and said to be so.
- New programs and new scripts have no comments.

### 0.5 The Lean gate

`check_lean.sh` does not see the new cases by itself (F9). The plan adds one group, `cost cases`, to `cost_mutants.collect`: the certificate of every program of `cases.txt` that has one. The group
must not be added to the list from which mutants are drawn, or the 6000 mutants change. Then the Lean checker and `check.py` are compared on every accepted case and on every case that the kernel
refuses. The stored counts in `lean_agreement.txt` change (decision U10).

No gap needs a new Lean rule or a new theorem if the recommendations are taken. Every gap that changes something changes the generator (`selfhost/rux.rux`), the test tools
(`interpret.py`, `bridge_cost.py`) or the example. `check.py` needs no change.

## 1. Calls through a function table

### Current state

- Refused with `a call through a function table has no cost`. Case: `clause/table_call`. Decision Q3.
- The proof does not model a table call at all (F7). A proved program cannot contain one, with or without cost. A cost clause needs a proved program.

So the cost part is the second step. The first step is the ordinary proof of a table call.

### What a cost-carrying table call would need

| # | Need | Where |
|---|---|---|
| 1 | The `requires` of every member is shown at the call, with the arguments put in. Without this a member can be entered outside its contract | generator |
| 2 | Only the facts that every member gives are known after the call. First version: none | generator |
| 3 | Every member has a `cost` clause, and the same number of parameters | generator |
| 4 | The table gives an edge to every member, for the test of circles and for the order of the blocks | generator |
| 5 | The certificate writes one `part call` per member and joins them with `part alt`. The bound is `math::max` of the clauses. No new line, so no kernel rule and no Lean rule | generator |
| 6 | The calls inside the index and the arguments are counted once, before the choice | generator |
| 7 | The bridge reads `fntable` and `call T[e](..)` and expects the same choice. The interpreter runs it | tools |

Point 5 is taken from section 5.1 of `cost-format.md` and was not tried. A large table gives a long chain: at most 8192 parts in a block.

### Recommendation

Keep the refusal, and keep it as a test. Support for table calls in proofs is a task of its own, and no program of the repository asks for a cost over a table.

### New cases

| Case | Purpose | Verdict | Who must agree |
|---|---|---|---|
| `clause/table_call_loop` | the refusal holds inside a loop with `iterations` | refused, `a call through a function table has no cost` | compiler only |
| `clause/table_no_cost` | a table call in a function without `cost`, under a caller with `cost`, is refused too | refused, `a called function has no cost clause:` | compiler only |

Estimated: 2. Both are expected to hold with the compiler of today; neither was run.

If the user asks for support instead (decision U1), add `table/ok_two`, `table/small_two`, `table/ok_in_loop`, `table/small_in_loop`, `table/wrong_requires` and `table/no_member_cost`, and turn
`clause/table_call` into an accepted case with a clause on `pick`.

Risk: low for the refusal. For support: medium. Point 1 is a soundness matter outside cost, and a mistake there would not be seen by the cost tests.

## 2. Binary search

### Current state

- `log/small_search` (`4 * ilog2(n) + 7`) and `log/open_search` (`4 * ilog2(n) + 8`) are refused. Both have `requires 0 <= n`.
- `cost-clauses.md` section 7 (then 6) names two causes. The probes found five.

### What is missing

| # | Missing | Evidence | Needed for |
|---|---|---|---|
| M1 | After an `if` that assigns the same variable in both branches, no fact about the variable is left | the `else` form is refused; the `continue` form is proved (F3) | the form with `else` |
| M2 | On entry: `(hi - lo) * pow2(0) <= n`. The generator does not unfold `pow2(0)` inside a product | F4 | every clause with `pow2` |
| M3 | In the step: from `2t <= s` and `s * pow2(k) <= n` follows `t * pow2(k + 1) <= n`. The kernel accepts the two product steps by rule R16 when written by hand (B.5.3). The generator does not find them | B.5.3 | halving |
| M4 | The bound of the iterations: from `pow2(k) <= n` follows `k <= ilog2(n)`. This is the derived law `le_ilog2`. It exists as `packages/math/laws/le_ilog2.oblig`, but rule R17 knows only the five base laws, so a program certificate cannot name it | `packages/math/laws/README.md` | `iterations k <= ilog2(n) + 1` |
| M5 | `ilog2(0)` has no value | F5 | `requires 0 <= n` |

For M4 the generator can write the induction of `le_ilog2` into the certificate of the program and apply it with rule R11. This was not tried. The first step of the implementation is one
certificate written by hand, accepted by all three checkers. If it cannot be written, stop and report, as C8 did.

For M5 no work on the generator helps. The clause needs `requires 1 <= n`, or `ilog2(math::max(n, 1))` in place of `ilog2(n)` (decision U4).

### The two clauses

| Form | Steps of the body | Clause |
|---|---|---|
| `if .. else` | `let` 1, `if` 1, one assignment 1 | `4 * ilog2(n) + 8` |
| `continue` | `let` 1, `if` 1, longer branch 2, `hi = mid` 1 | `6 * ilog2(n) + 10` |

The counting rules add the statement after the `if` to the branch that ends with `continue`. So the second clause is larger than every run.

### New cases

All are in `log/`, have `requires 1 <= n && n <= 64` unless said otherwise, and need both checkers and the bridge. Rows with `error:` must be refused by the Rux kernel, `check.py` and the Lean checker.

| Case | Tests | Content | Verdict | Today |
|---|---|---|---|---|
| `ok_search_continue_const` | the baseline | `continue` form, `@bound(20)`, `cost 124`, no `iterations` | accepted | passes |
| `small_search_continue_const` | the baseline | `cost 123` | refused, `error:` cost may be higher | passes |
| `ok_search_else_const` | M1 alone | `else` form, `@bound(20)`, `cost 84` | accepted | red |
| `small_search_else_const` | M1 alone | `cost 83` | refused, `error:` | red |
| `wrong_merge_arm` | M1 is sound | `lo = mid + 2`, so the invariant is false after one branch | refused, `error:` invariant may not be preserved | to be run |
| `wrong_merge_stale` | M1 keeps no old fact | the invariant says `hi == n` while one branch assigns `hi` | refused, `error:` invariant may not be preserved | to be run |
| `ok_halve` | M2 and M3 | `s = s / 2`, `iterations q <= 20`, invariant `s * pow2(q) <= n` | accepted | red |
| `wrong_halve_entry` | M2 is sound | invariant `s * pow2(q) <= n - 1` with `s == n` on entry | refused, `error:` may not hold on entry | to be run |
| `wrong_halve_step` | M3 is sound | `s = s - 1` in place of `s = s / 2` | refused, `error:` may not be preserved | to be run |
| `ok_halve_log` | M4 | `iterations q <= math::ilog2(n)`, `cost 2 * math::ilog2(n) + 3` | accepted | red |
| `small_halve_log` | M4 | `cost 2 * math::ilog2(n) + 2` | refused, `error:` cost may be higher | red |
| `ok_search_else` | all | `4 * math::ilog2(n) + 8` | accepted | red |
| `ok_search_continue` | all but M1 | `6 * math::ilog2(n) + 10` | accepted | red |
| `wrong_search_iterations` | the bound is exact | `iterations k <= math::ilog2(n)` | refused, `error:` more iterations | red |

A red `error:` case is refused today with another message, or has no certificate.

Estimated: 14. `log/small_search` and `log/open_search` stay as they are: with `requires 0 <= n` both stay refused (M5). Their message may change; each change is listed with its reason.

Risk: high. M1 changes ordinary proofs, not only cost, so every `.oblig` file of a program with such an `if` may change. C.3 says that programs without ghost functions and without `cost` give the same
bytes before and after; M1 cannot meet that if it adds facts everywhere. Adding the facts only when an obligation is otherwise not shown keeps the old bytes, and is what the plan asks for.
The counts of `check_proof`, `check_rux`, `attack` and `attack_div` are the guard. M4 may be impossible with the rules of today.

## 3. Real programs

### Current state

No program of the repository outside `selfhost/cost/` has a `cost` clause. `scan` in `examples/employee/employee.rux` cannot have one: it makes system calls and its `@bound` is 1000000 (B.5.5).

### The choice

Two functions of `examples/employee/staff/field.rux`, with the three functions that they call: `add` and `put`. `put` writes one byte of JSON text and is used for every byte of a name or a role.
No function of them makes a system call.

| Function | Clause | Accepted | 1 less refused | Longest run, counted by hand |
|---|---|---|---|---|
| `size` | `cost 5` | yes | yes | 4 |
| `at` | `cost 4` | yes | yes | 3 |
| `hex` | `cost 3` | yes | yes | 2 |
| `add` | `cost 12` | yes | yes | 9 |
| `put` | `cost 112` | yes | yes | 65 |

The clauses are upper bounds under the counting rules. They are not tight for the real run, because a statement after an `if` with `return` is counted on both paths, and each caller pays the clause of
the callee. The document of the example must say this.

No function with a loop is chosen. The loops of the application (`text`, `write`, `scan`, `flush`) end in system calls or call the JSON library. Loops stay covered by `selfhost/cost/` only.

### How the clauses are checked against the counting interpreter

| # | Step | State today |
|---|---|---|
| 1 | The application builds as proved with the five clauses, and its bytes are those without them | done in a copy: yes |
| 2 | The Rux kernel, `check.py` and the Lean checker accept the certificate | done for the first two on a one-file copy: `proved 126` |
| 3 | `interpret.py` runs each function with random arguments that meet `requires`; no run takes more steps than the clause | does not work: it does not read `region x: [u8; N]`, has no contents for this region, and does not read `use` |
| 4 | `bridge_cost.py` matches the five blocks with the source | four are `ok`; `put` is `not bridged: argument 2 of a call to add cannot be evaluated` |

So two tool changes come first: the interpreter reads the regions of this file, and the bridge accepts an argument such as `hex(c / 16)` or `c & 15` when the clause of the callee does not use that
parameter. The second change must not make the bridge accept a call with another function or another number of arguments.

The test runs on a one-file copy (`cost/real/`), and a small check compares the text of the five functions in the copy with `field.rux`, so the copy cannot drift.

### New cases

| Case | Purpose | Verdict | Who must agree |
|---|---|---|---|
| `real/ok_field` | the five functions with the five clauses | accepted | both checkers, bridge for all five, interpreter |
| `real/small_field_size` | `size` with `cost 4` | refused | both checkers |
| `real/small_field_at` | `at` with `cost 3` | refused | both checkers |
| `real/small_field_hex` | `hex` with `cost 2` | refused | both checkers |
| `real/small_field_add` | `add` with `cost 11` | refused | both checkers |
| `real/small_field_put` | `put` with `cost 111` | refused | both checkers |

Estimated: 6. The gates `check_employee` (20) and `check_employee_rules` (59) must not change.

Risk: low. A later change of `field.rux` can make a clause false; the build of the application then fails, which is the purpose.

## 4. `f64` in contracts

### Current state

`rux-proof.md` D-P80 and D-P81 removed the facts of `f64` comparisons and refuse them in `requires`. A hole is left in `ensures` and `invariant`: an `f64` comparison that stands next to a part that
gives a fact gets no obligation and no refusal. The contract is reported as proved. No case of `selfhost/cost/` has an `f64` value.

What the hole does and does not do:

- The run-time check of `ensures` and `invariant` stays in a proved program (D-P77). So F1 stops with exit code 63.
- The caller gets no fact from the dropped part, so no index or arithmetic proof rests on it.
- A cost claim is not broken by it: a run that stops takes fewer steps.
- With `<=` or `>=` and NaN the check passes too (F2). That is how the language compares `f64`, not a fault of the proof.
- With a ghost function in the same clause the build is refused. That matters, because such a part has no run-time check.

### Cases

All are in `f64/`. The expected verdict is the one after a fix. This plan does not fix the hole.

Refused today, added to `cases.txt` now:

| Case | Clause | Message | Who must agree |
|---|---|---|---|
| `refused_ensures_alone` | `ensures x == x` | `an ensures atom the proof slice does not model` | compiler only |
| `refused_requires` | `requires x == x && 0 < 1` | `the proof slice cannot show this requires` | compiler only |
| `refused_ghost_mix` | `ensures result == math::max(0, 0) && x == x` | `a contract with a ghost function takes only comparisons of i64 values` | compiler only |
| `refused_disjunct` | `ensures result == 1 \|\| x < 1.0 \|\| 1.0 <= x` | `an ensures disjunct must be a conjunction of at most two comparisons` | compiler only |

Accepted today and wrong. Kept in `f64/pending.txt`, not in `cases.txt`, until the fix (decision U5):

| Case | Clause and argument | Expected | Today |
|---|---|---|---|
| `wrong_ensures_and` | `result == 0 && x > 100.0`, `f(0.5)` | refused | built, exit 63 |
| `wrong_ensures_nan` | `result == 0 && x == x`, NaN | refused | built, exit 63 |
| `wrong_ensures_le` | `result == 0 && x <= x`, NaN | refused | built, exit 0 |
| `wrong_invariant_alone` | `invariant x == x`, NaN | refused | built, exit 63 |
| `wrong_invariant_and` | `invariant 0 <= i && x > 100.0` | refused | not run |
| `wrong_ensures_cost` | the first case with `cost 1` | refused | not run |

A small script runs the pending list and says `still built` for each. It fails when one becomes refused, so that the row is then moved to `cases.txt`.

Estimated: 10.

Risk: of the cases, low. Of leaving the hole: the word "proved" is wrong for such a contract. A fix can refuse programs that build today, so it needs its own count of changed outputs.

## 5. aarch64 and wasm

### Current state

- No cost case runs through the aarch64 or the wasm backend.
- The cost clause is checked by the generator and the checkers, from the source, before any backend. The claim counts source statements, not instructions.
- `test_programs.py` shows that the `.rl` program is the same with and without the ghost clauses. Both backends start from that program.
- `@depth` is refused by both backends (`highlevel.md`). Confirmed for aarch64 by a probe; not run for wasm.

### Is a cost check needed there

No second check of the numbers. What can go wrong on these targets is that a clause changes the program or that the program behaves differently, so the steps of the source do not happen. Both are
visible without a new checker.

### The test

One new part `targets` of `check_cost.sh`, over every accepted row of `cases.txt`:

| # | Step | Expected |
|---|---|---|
| 1 | Build with and without the clauses through the aarch64 and the wasm backend | the same bytes |
| 2 | Run the wasm module under `node` | the number of the row |
| 3 | Programs with `@depth` | refused by name by both backends |
| 4 | Run the aarch64 program | only on an aarch64 host, else reported as not run, as `check_aarch64.sh` does |

Programs that the wasm backend does not cover are reported as `not ported` and counted, not passed. The red trial: give the part a case whose "without" text lacks one statement; step 1 must fail.

Estimated: 0 new programs; one script.

Risk: low. The part needs `node`. The number of parts of `check_cost` goes from 8 to 9 (decision U9).

## 6. Branches and `switch` on unions

### Current state

The summary "no cost examples" is partly wrong:

| Shape | Existing case |
|---|---|
| `if`, `else if` | `clause/ok_branch`, `clause/small_branch` |
| nested `if` | `depth/ok_two_branches`, `depth/small_two_branches` (only with recursion) |
| a loop inside an `if` | `loop/ok_in_branch` (no small case) |
| a branch that returns | `depth/ok_down` (only with recursion) |
| `switch` | none. Refused in a function with `cost` (F6) |

B.3.2 already gives the rule for `switch`: 1, plus the calls in the selector, plus the largest arm. The certificate needs no new line: a chain of `part alt`. Work: the generator, `bridge_cost.py`,
`interpret.py`. Binding the payload of a union arm is not a statement and costs 0; the text of `cost-clauses.md` must say so.

### Early return

The counting rules add the statements after the `if` to the branch that returns. Probe: a function whose longest run takes 6 steps is accepted with `cost 8` and refused with 7 and with 6. The
clause is safe and not tight. The cases below record this, so that a change of the rule is seen (decision U8).

### New cases

| Case | Purpose | Verdict |
|---|---|---|
| `branch/ok_nested` | three levels of `if`, the longest branch is not the first | accepted |
| `branch/small_nested` | 1 less | refused |
| `branch/ok_early_return` | the branch with `return` is the longer one | accepted at 8 |
| `branch/small_early_return` | `cost 7`, although every run takes at most 6 | refused |
| `branch/ok_return_in_loop` | `return` inside the body of a loop with `iterations` | accepted |
| `branch/small_return_in_loop` | 1 less | refused |
| `switch/ok_int` | integer arms and `else` | accepted |
| `switch/small_int` | 1 less | refused |
| `switch/ok_calls` | a call in the selector and calls in the arms | accepted |
| `switch/small_calls` | 1 less | refused |
| `switch/ok_union` | `switch R[i]` with arms of 1, 2 and 3 statements and payloads | accepted |
| `switch/small_union` | 1 less | refused |
| `switch/ok_return` | one arm returns, statements follow | accepted |
| `switch/small_return` | 1 less | refused |
| `switch/ok_in_loop` | `switch` in a loop body | accepted |
| `switch/small_in_loop` | 1 less | refused |

Estimated: 16. Accepted rows need both checkers, the bridge and the interpreter. Refused rows are `error:` rows for both checkers and the Lean checker. All `switch` rows are red today.

Not checked: whether the ordinary proof accepts every union `switch` that these cases need. If it does not, `ok_union` stops at a report.

Risk: medium. The bridge is the only check that the choice in the certificate has every arm. A generator that loses an arm gives a smaller cost that both checkers accept. So the trial for the bridge
is: remove the largest arm from the certificate, and the bridge must say `FAIL`.

## 7. Cases at the boundary

### Current state

The weakness is not in the numbers: in all accepted cases the clause is already exact (F10), except the one that is loose on purpose. It is that many accepted cases have no committed partner that is
1 smaller, so a later change that makes the generator count less would not fail.

Accepted cases with no such partner: `clause/ok_slack`, `loop/ok_break`, `loop/ok_top`, `loop/ok_through_let`, `loop/ok_between`, `loop/ok_two_loops`, `loop/ok_in_branch`, `nested/ok_call_pairs`.
`loop/ok_total` and `loop/ok_sum` have partners; `depth/ok_down_loose` shares its boundary with `depth/small_down`.

`iterations` minus 1 is committed only for a simple `while` (`loop/wrong_fewer`, `loop/wrong_uncosted`).

### By loop kind

| Loop kind | Clause 1 less | `iterations` 1 less | New |
|---|---|---|---|
| `while`, `@bound` only | `loop/small_constant` | not used | |
| `while` with `iterations` | `loop/small_sum` | `loop/wrong_fewer` | |
| `loop`, `@bound` only | `loop/small_plain_loop` | not used | |
| `loop` with `iterations` and `break` | none | none | `loop/small_break`, `loop/wrong_break_fewer` |
| `continue if` | no accepted case | none | `loop/ok_continue_if`, `loop/small_continue_if` |
| nested, inner and outer | `nested/small_pairs`, `small_cube`, `small_triangle` | none | `nested/wrong_inner_fewer`, `nested/wrong_outer_fewer` |
| two loops in a row | none | none | `loop/small_two_loops` |
| loop in a branch | none | none | `loop/small_in_branch` |
| loop between statements | none | none | `loop/small_between` |
| `@bound` from a constant of the file | none | not used | `loop/small_top` |

### By call kind

| Call kind | Today | New |
|---|---|---|
| `let`, `return` expression | `clause/small_call` | |
| two calls of a function with loops | no partner | `nested/small_call_pairs` |
| call in a loop body, fixed and growing argument | `loop/small_total`, `small_growing_call` | |
| call in the test of a loop | `loop/small_test_call` | |
| call in the condition of an `if`, both sides of `&&` | `clause/small_condition` | |
| call to itself | `depth/small_down`, `small_frame_loop` | |
| call as the argument of a call | none | `call/ok_argument`, `call/small_argument` |
| call in the index of a compound assignment (counted once) | none | `call/ok_compound_index`, `call/small_compound_index` |
| call in the index and in the value of a store | none | `call/ok_store`, `call/small_store` |
| call of a function of another module | none for cost | `call/ok_module`, `call/small_module` |

And `clause/small_slack` for `clause/ok_slack`.

### New cases

| Group | Cases | Count | Verdict |
|---|---|---|---|
| partners of existing cases | `small_break`, `small_two_loops`, `small_in_branch`, `small_between`, `small_top`, `small_call_pairs`, `small_slack` | 7 | refused |
| `iterations` 1 less | `wrong_break_fewer`, `wrong_inner_fewer`, `wrong_outer_fewer` | 3 | refused |
| `continue if` | `ok_continue_if`, `small_continue_if` | 2 | one accepted, one refused |
| call kinds | the four pairs above | 8 | four accepted, four refused |

Estimated: 20. All need the compiler as it is, so they come first. The 7 partners were tried in the form "clause - 1" and are refused today. The other 13 were not run. A new accepted case that is
refused, or a new "1 less" case that is accepted, is a finding and stops the step.

`call/ok_module` needs the interpreter to read `use`, or is listed as not counted.

Risk: low.

## 8. Order

| Step | Content | Changes | Entry condition |
|---|---|---|---|
| S1 | gap 7; the two cases of gap 1; the four refused cases and the pending list of gap 4; the Lean group `cost cases` | tests only | decisions U5, U10 |
| S2 | gap 5 | tests only | U9 |
| S3 | gap 3 | interpreter, bridge, `field.rux` | S1, U7 |
| S4 | gap 6 | generator, bridge, interpreter | S1, U8 |
| S5 | gap 2, in this order: M1, then M2 and M3, then M4 | generator | S1, U2, U3, U4 |

The fix of the `f64` hole and support for table calls are separate tasks.

Every step ends with `check_cost.sh`, `check_lean.sh` and the gates of C.3 of `crosskernel-and-cost.md`. A step that would change one of those counts stops and reports.

## 9. Decisions for the user

| # | Question | Recommendation | If not |
|---|---|---|---|
| U1 | Keep the refusal of table calls (decision Q3)? | Yes, and keep it as a test | support needs the ordinary proof of table calls first |
| U2 | Path facts after an `if` in the generator (M1)? | Yes, used only when an obligation is otherwise not shown, so old certificates keep their bytes | binary search is written with `continue`, and its clause is `6 * ilog2(n) + 10` |
| U3 | How does a program certificate get `le_ilog2` (M4)? | The generator writes the induction into the certificate. No kernel change, no Lean theorem. Try one by hand first | a sixth law: a change of `selfhost/proof/laws.rux`, `check.py`, the Lean checker, and a new theorem |
| U4 | `ilog2(n)` with n = 0 (M5)? | Keep the kernel as it is. Write `requires 1 <= n` or `ilog2(math::max(n, 1))` | a new law for n <= 0, in both checkers and in Lean |
| U5 | Where do the wrong `f64` cases wait? | In `f64/pending.txt` with a script that reports them | left out until the fix, and the hole has no test |
| U6 | Fix the `f64` hole, and how? | Yes, as its own task, soon. The generator refuses every `f64` comparison in `ensures` and `invariant` of a proved program, as D-P81 does for `requires` | the hole stays and is written in `cost-clauses.md` and `rux-proof.md` |
| U6b | `<=` and `>=` on `f64` are true for NaN (F2). Change it? | Not in this plan. Write it in the language document and decide separately | it changes compiled programs on all targets |
| U7 | Put the five clauses into `examples/employee/staff/field.rux`? | Yes. The bytes of the program do not change | only the copy under `selfhost/cost/real/` has them, and no real program has a cost |
| U8 | Support `switch` in cost, and keep the loose count for early return? | Yes to both. A tighter count for `return` needs a new certificate line, so a kernel and a Lean change | `switch` stays refused |
| U9 | A ninth part `targets` in `check_cost.sh`? | Yes | the test is a script outside the gate |
| U10 | Give the certificates of the cases to the Lean comparison? The stored counts change | Yes | "the Lean gate accepts the new cases" is not tested |

No decision asks for a change of `selfhost/proof/oblig.rux`.

## 10. Not checked for this plan

- `check_lean.sh` and the other gates of C.3 were not run. `check_cost.sh` was.
- The certificate of the five real functions was not given to the Lean checker.
- The longest runs of section 3 (4, 3, 2, 9, 65) are counted by hand, because the interpreter cannot run these functions yet.
- M4 (the induction of `le_ilog2` inside a program certificate) and the `alt` chain for table calls were not tried.
- The wasm backend was not run. No aarch64 program was run.
- The proof of `switch` on a union, without cost, was not tried.
- Cases marked "to be run" or "not run" are expectations.

## Lower bounds and sorting

### Decisions taken

Taken on 2026-12-26, before the first change. They answer L.8 and hold where the plan below says something else.

| # | Decision |
|---|---|
| D-L1 | The order of L.7 is followed: the upper-bound cases (T1, T2) come first, then `cost_min` |
| D-L2 | `cost_min` starts with straight code, branches, calls, and loops whose count is fixed: from a constant to n, step 1. The generator derives the count. There is no new loop syntax |
| D-L3 | The claim is about runs that return, and the count of a loop must fit its `@bound` |
| D-L4 | A function that is called and has no `cost_min` counts 0 |
| D-L5 | A lower bound over an exit that depends on data (T6) is not done in this run |
| D-L6 | The lower bound of comparison sorting (kind (d)) is not in the compiler |
| D-L7 | Cost clauses stay optional |
| D-L8 | `selfhost/proof/oblig.rux` stays frozen. It knows only the line words `cost`, `part` and `total`, so the block of L.3 begins with `cost min F`, not with `costmin F`. An old checker still refuses the file as malformed, because it needs a number after the first name |

### Result of the first phase

T1 to T4 are done, and T5 for the loops of D-L2. The language is section 6 of `cost-clauses.md`, the certificate section 7 of `cost-format.md`, the Lean theorems are `cost_min_sound`,
`text_cost_min_sound` and `cost_min_reached` (`crosskernel-lean.md`).

| Plan | Result |
|---|---|
| L.4 | the 33 cases are in `../cost/min/`, with the verdicts of the table |
| L.6 | `../cost/sort/`: `ok_insertion`, `small_insertion`, `ok_selection`, `small_selection`, `ok_bubble`, `ok_counting`, `ok_bubble_min`, `ok_counting_min`. The clauses are those of `examples/sort`, not those measured in L.5 |
| kind (c) | `../cost/sort/worst.txt`: 16 named inputs with their counted steps, tested by `test_bounds.py`. Only for n = 1 is the clause reached. Nothing is claimed about the worst input |
| L.1, "every claimed value is at least 0" | asked for the number of iterations and for the value of a call. Not asked for an `alt`: the Lean proof goes through without it |
| `wrong_block_as_upper` | the program is refused by the generator. The certificate that mixes the two kinds is an example of `cost-format.md` 7.5, and all three checkers refuse it |

Open: the linear lower bound of `sort/ok_selection`, because its inner loop starts at i + 1 and D-L2 allows a constant start only; T6; kind (d); heap sort and bottom-up merge sort.

### The plan

Status: the plan as it was written. Written 2026-12-26 at head `256165fa`.

Files read for this section: this file, `crosskernel-and-cost.md` (Part B, C.1 to C.3, the decisions), `cost-format.md`, `cost-clauses.md`, `rux-proof.md` (D-P100 to D-P102, by search),
`../cost/cases.txt`, `../cost/interpret.py` (parts), `../cost/test_programs.py` (part), `../cost/log/ok_halve_log.rux`, `../cost/nested/ok_triangle.rux`, `../check_cost.sh`. The
sorting probes were small programs in a temporary folder outside the repository, built with `selfhost/build/rulc` and run with `interpret.py`. They are not committed.

### L.1 The new clause

The clause `cost F` of `cost-clauses.md` is an upper bound only. The new clause is `cost_min F`, written beside it, with F in the same grammar (`+ - *` over parameters, constants,
integers and ghost functions, values at entry).

Obligation: every run of the function that starts with its `requires` true **and returns** takes at least F steps.

"And returns" is needed. A run that ends with a trap (exit 70, 71, 75, 78), a failed contract (63) or `sys_exit` stops early and can take any smaller number of steps. So a
function that never returns meets every `cost_min`. To keep the common case from being empty, a loop under `cost_min` must also have an upper number of iterations that fits
its `@bound` (L.4).

Steps are the steps that are executed, as `interpret.py` counts them. The upper rules of section 3 of `cost-clauses.md` cannot be turned round, because they count more than a
run does.

| Text | Lower count |
|---|---|
| a statement | 1, plus the lower counts of the calls in it |
| `if` | 1, plus the condition, plus the **smaller** branch (0 without `else`) |
| `switch` | 1, plus the selector, plus the **smallest** arm (0 when no arm can run) |
| statements after an `if` with `return` | counted only on the paths that reach them |
| loop with at least E iterations | 1, plus E * (lower body + 1), plus the calls in the condition E + 1 times |
| call of g | the `cost_min` of g at the arguments; 0 when g has none |

A called function without `cost_min` counts as 0. That is sound for a lower bound, so no refusal is needed, unlike `cost`.

Every claimed lower value of a part must be shown to be at least 0 from the `requires` alone. Without this an outer loop can multiply a negative body by a negative count and
claim too much. This is the mirror of section 5.3 of `cost-format.md`.

### L.2 Four kinds of bound

| Kind | Statement | What it needs |
|---|---|---|
| (a) upper bound, one program | every run takes at most F steps | built: `cost F` |
| (b) lower bound, one program, every input | every returning run takes at least F steps | `cost_min F`: a new certificate block, three checkers, a Lean theorem |
| (c) tight worst-case bound | no run takes more than F, and one named input takes F | (a) by proof, plus a named input and a test |
| (d) lower bound for a class of algorithms | every comparison sort needs on the order of n log n comparisons for some input | a separate Lean development; not in the compiler |

**(b), first version: exact loops.** `while i < n @bound(N)` where i starts at a constant c, the body has `i += 1` exactly once at its top level, the loop does not change n, and
there is no `break`, `continue` or `return` inside. With `requires c <= n` the loop runs exactly n - c times. No new loop syntax: the generator keeps a hidden counter K with the
invariant `K == i - c`, proves at the exit (invariant and `i >= n`) that K >= n - c, and proves n - c <= N from the `requires`.

**(b), later: data-dependent exits.** A loop with `break`, `return` or a second condition has several exits. Each exit needs its own obligation "K >= E here". The invariant must
tie the reason for leaving to the count. Example, the inner loop of insertion sort, `while 0 < j && go == 1` with i >= 1: the true lower number of iterations is 1. To prove it
the invariant needs `1 <= go + K`, together with `K >= i - j`. At the exit, `j <= 0` gives K >= i >= 1, and `go == 0` gives K >= 1. A linear search that can stop at index 0
has only the lower bound "1 iteration", for any clever invariant: the bound is over every input.

**(c)** is an existence statement. The upper bound is proved for all inputs. The second half is one input, stored in the case folder, and the count that `interpret.py` gives
for it. `interpret.run(source, function, arguments, contents)` already takes the contents of regions.

| Claim | How it is supported |
|---|---|
| no input of size n takes more than F(n) | proved, by three checkers |
| the named input of size n takes exactly G(n) steps | tested, for the sizes that the test runs |
| F(n) - G(n) is small | tested, for those sizes |
| the named input is the worst for every n | **not** claimed |

It is tight only when F(n) = G(n) for the tested n. With integer coefficients and no division, a triangular count such as 2n(n-1) can be written, but a bound from a nested loop
is at present a rectangle (the inner loop costs its largest run every time), so F is often far above G. Closing that gap needs sums, which the clause language does not have.

**(d)** is a theorem about all algorithms of a model, not about a program. It needs: decision trees over comparisons; a tree of depth d has at most 2^d leaves; a correct sort of
n distinct values needs n! leaves; so d >= log2(n!). The Lean project of the repository already imports Mathlib (`lean/Proof.lean`). Estimate by hand, not measured: 100 to 300
lines of Lean. A link from a Rux program to such a tree (which steps are comparisons, and that the program reads its input only through them) is a much larger work and was not
estimated. **Out of scope of this plan.** `cost_min` never states anything of kind (d).

### L.3 Certificate and checkers

`cost_min` needs its own block, for example `costmin F ... | LIN`, with parts `zero`, `one`, `seq`, `alt`, `iter`, `call` and `total`. The goals are the other way round: for
`alt` with value L, U(A) - L >= 0 and U(B) - L >= 0; for `total`, U(A) - LIN >= 0. A block of its own means that an old checker refuses the file as malformed and cannot read a
lower block as an upper one.

Changes: the generator in `selfhost/rux.rux`, `selfhost/proof/cost.rux` (1026 lines today; decision Q5 allows 1500), `crosskernel/check.py`, the Lean checker with a soundness
theorem that mirrors `CrossCheckerCostSound.lean`, `bridge_cost.py`, and the tests. `selfhost/proof/oblig.rux` stays frozen. That `cost.rux` has room enough is an estimate.

### L.4 Cases for `cost_min`

All files are in `selfhost/cost/min/`. "All" means the Rux kernel, `check.py` (Python) and the Lean checker. A row with `error:` is a certificate that all three must refuse. A
row "generator" is refused before there is a certificate, so only the compiler decides and no Lean rule is involved.

| Case | Purpose | Verdict | Who must agree | New Lean rule |
|---|---|---|---|---|
| `ok_straight` / `wrong_straight` | exact count; 1 more | accepted / error | all | `one`, `seq`, `total` |
| `ok_branch` / `wrong_branch_larger` | smaller branch; claims the larger one | accepted / error | all | `alt` |
| `ok_no_else` / `wrong_no_else` | a missing `else` counts 0 | accepted / error | all | `alt`, `zero` |
| `ok_sum` / `wrong_sum` | exact loop 0 to n, `3 * n + 4` / `3 * n + 5` | accepted / error | all | `iter` |
| `ok_from_two` / `wrong_from_two` | start at 2, `requires 2 <= n` | accepted / error | all | `iter` |
| `ok_constant_loop` / `wrong_constant_loop` | n is a constant | accepted / error | all | `iter` |
| `ok_nested` / `wrong_nested` | rectangle of two loops | accepted / error | all | `iter` |
| `ok_call` / `wrong_call` | the `cost_min` of a callee at its arguments | accepted / error | all | `call` |
| `ok_call_unclaimed` / `wrong_call_unclaimed` | a callee without `cost_min` counts 0 | accepted / error | all | `call` |
| `ok_both_exact` | `cost` and `cost_min` are the same formula | accepted | all | both blocks |
| `ok_ghost_max` | `math::max(n - 1, 0)` in the clause | accepted | all | existing law of `min` |
| `wrong_part_negative` | a part claims a value that is not shown to be at least 0 | error | all | the condition of L.1 |
| `wrong_block_as_upper` | a lower block presented where an upper one is needed | error | all | separate blocks |
| `refused_start_above` | `requires` allows n < c | generator | compiler | none |
| `refused_step_two` | `i += 2` | generator | compiler | none |
| `refused_two_writes` | the counter is written twice | generator | compiler | none |
| `refused_moving_bound` | the body changes n | generator | compiler | none |
| `refused_break` | `break` in the loop | generator | compiler | none |
| `refused_return` | `return` before the last statement | generator | compiler | none |
| `refused_continue` | `continue` in the loop | generator | compiler | none |
| `refused_self_call` | recursion | generator | compiler | none |
| `refused_over_bound` | `requires` allows n - c > `@bound` | generator | compiler | none |
| `refused_two_clauses` | two `cost_min` | generator | compiler | none |
| `refused_result` | `result` in the clause | generator | compiler | none |

Count: 9 pairs (18 files), 4 single rows with a certificate, 11 generator rows: 33 cases. The eight sorting cases of L.6 bring the total of this section to 41. None is
written or run.

Each `cost_min` case also needs: the bridge (remove a statement from the certificate or the source and see `FAIL`), a random test that no returning run of `interpret.py` takes
fewer steps than the clause, and membership in the Lean group of section 0.5.

### L.5 Sorting

M = measured with a probe on 2026-12-26. H = argued by hand only. "Expressible" means that the compiler of today accepts some clause of the stated order; for lower bounds nothing
is expressible today, so the column says what the plan of L.1 to L.4 would give.

| Sort | True count | Upper today | Lower with `cost_min` | What blocks | Cases to add |
|---|---|---|---|---|---|
| insertion, with early stop | n to n^2 (M, three inputs) | yes, `9n^2 + 9n + 9` accepted (M) | n only, and that is the truth for sorted input (H) | the exact `8n - 5` of sorted input needs the data-dependent exit of L.2 (b); first version refuses it | `sort/ok_insertion`, `sort/small_insertion` |
| insertion, inner loop runs to 0 | n^2 for every input (M) | yes, `8n^2 + 9n + 9` accepted, `4n^2 + 9n + 9` refused (M) | n only: the inner count is i, its smallest value is 0 (H) | a triangle needs a sum | none beyond the row above |
| selection, inner loop from i + 1 | n^2, the same for three inputs (M), for every input (H) | yes, `7n^2 + 9n + 9` accepted when the update of the index of the minimum is the last statement of the inner body (M); refused when `j += 1` follows it (M) | n only (H); n^2 if the inner loop runs over all j (H) | after an `if` an assigned variable has no fact; only when the `if` is the last statement of the loop body is the invariant shown once for each path (D-P100); a triangle needs a sum | `sort/ok_selection`, `sort/small_selection` |
| bubble, fixed passes | n^2 (M) | yes, `7n^2 + 9n + 9` accepted (M) | n^2 when both loops are full loops (H) | none for the orders; not tight | `sort/ok_bubble`, `sort/ok_bubble_min` |
| counting, fixed key range 16 | n (M) | yes, `12n + 200` accepted, `10n + 90` and `8n + 200` refused (M) | n, and close to the upper bound (H) | the form that empties one bucket at a time is n + k in total but n * k in the clause; use running totals | `sort/ok_counting`, `sort/ok_counting_min` |
| heap | n log n worst, n when all keys are equal (H) | only parts: one walk down the tree, `4 * ilog2(n) + 20`, accepted (M); building the heap refused in the form tried (M) | n only (H), and that is the truth for equal keys | the invariant `pow2(q) <= i + 1` with a doubling index was not tried; a fuel variable that is halved was tried and its invariant was refused, probably because of the updates of the child index inside nested `if`s (H) | `sort/ok_heap` only after a probe succeeds |
| merge, recursive | n log n | **no**: two calls on one path are refused (M; C7, case `depth/two_calls`) | no | recursion with two calls needs a recurrence, which the certificate cannot state | none; keep the refusal |
| merge, bottom-up, one flat loop per pass | n log n for every input (H) | likely: a halving counter of passes around a full loop accepts `3n * ilog2(n) + 3n + 4 * ilog2(n) + 7` (M). The merge body itself was not written | n * (number of passes), of order n log n (H): needs `ilog2(n) <= K` at the exit, from a second invariant `(s + 1) * pow2(K) >= n`; this law in a program certificate was not tried | a counter that doubles, `w == pow2(p)`, is refused (M), so the passes are counted by halving | `sort/ok_merge_bottom_up`, after a probe of the full body |
| quick | n^2 worst, n log n average (H) | recursive: no, two calls. With an explicit stack: only the worst case n^2 (H), not tried | n only (H) | a clause bounds every input, so the best upper bound is the worst case; the total work of all partitions is amortised over a stack, so even n^2 is a product of two loop bounds; average cost is not expressible | none in the first version |

Measured steps of the probes at n = 64, regions filled with sorted, reversed and equal values:

| Probe | sorted | reversed | equal | accepted clause at n = 64 |
|---|---|---|---|---|
| selection | 8579 | 8579 | 8579 | 29257 |
| insertion with early stop | 507 | 12414 | 507 | 37449 |
| insertion to 0 | 6303 | 12351 | 6303 | 33353 |
| bubble | 12355 | 18403 | 12355 | 29257 |
| counting | 806 | 806 | 806 | 968 |

Reversed input is the worst input for insertion and bubble because every pair is out of order (H). Three inputs do not show it.

Other limits seen in the probes: a function takes at most 4 parameters, and no probe checked that its output is sorted. A cost claim says nothing about correctness.

### L.6 Sorting cases

| Case | Content | Verdict | Who must agree | New Lean rule |
|---|---|---|---|---|
| `sort/ok_insertion` | upper bound, plus the reversed input as the named worst case of kind (c) | accepted | all, bridge, interpreter | none |
| `sort/small_insertion` | the clause below the count of the reversed input | error | all | none |
| `sort/ok_selection` | upper and, after `cost_min`, the linear lower bound | accepted | all | those of L.4 |
| `sort/small_selection` | a clause below the measured count | error | all | none |
| `sort/ok_bubble` | upper bound | accepted | all | none |
| `sort/ok_bubble_min` | quadratic lower bound of two full loops | accepted | all | those of L.4 |
| `sort/ok_counting` | upper bound | accepted | all | none |
| `sort/ok_counting_min` | linear lower bound | accepted | all | those of L.4 |

Heap sort and bottom-up merge sort get cases only after a probe shows that the generator can find the proof. Each "small" clause must be below a count that was measured,
otherwise the case only shows that the proof is weak.

### L.7 Order

| Step | Content | Entry condition |
|---|---|---|
| T1 | upper sorting cases (no compiler change); red test: the `small_` rows | user's approval |
| T2 | the named worst-case input and its test, kind (c) | T1 |
| T3 | the `costmin` block in `cost-format.md`, then `check.py` and the Lean checker with its theorem, on hand-written certificates; red test: all are malformed today | U-L1, U-L2 |
| T4 | `cost_min` in the language for straight code, branches and calls; then exact loops; red test: `ok_sum` does not parse | T3 |
| T5 | sorting lower bounds | T4 |
| T6 | data-dependent exits, a separate plan | T5 |

Gates after every step: `check_cost.sh`, `crosskernel/check_lean.sh`, `check_crosskernel.sh` and the list of C.3 in `crosskernel-and-cost.md`. Their counts are to be run before
T1 to fix the baseline. None of them was run for this section.

### L.8 Decisions for the user

| # | Question | Recommendation | If not |
|---|---|---|---|
| U-L1 | Build `cost_min` at all? The sorting upper bounds (T1, T2) do not need it | Do T1 and T2 first, then decide on T3 | a kernel and Lean change before any use is shown |
| U-L2 | Claim for returning runs only? | Yes, and require that the loop count fits `@bound`, so the claim is not empty | a claim about all runs is false for every run that traps |
| U-L3 | Name and place: `cost_min F` beside `cost F`? | Yes | one clause with two bounds changes the parser of `cost` |
| U-L4 | No new loop syntax for exact loops | Yes: the generator derives the count | an `iterations` clause with a lower side, needed later in any case for T6 |
| U-L5 | A callee without `cost_min` counts 0 | Yes | every callee needs both clauses |
| U-L6 | Kind (c) as a tested statement beside the proof | Yes, and write "tested" wherever it is reported | no statement about tightness |
| U-L7 | Kind (d), comparison sorts in Lean | Not in this plan | a separate task, estimate in L.2 |
| U-L8 | Recursive merge and quick sort | Leave refused; use the iterative forms | a rule for two calls on one path: a recurrence in the certificate, not designed |

### L.9 Not checked

- No `cost_min` exists, so every statement about lower bounds is by hand.
- The soundness argument of L.1 and L.3 is by hand. No Lean text was written.
- The bottom-up merge body, heap sort as a whole, quick sort with a stack and the law `ilog2(n) <= K` inside a program certificate were not tried.
- The probes were not run through the Lean checker or the bridge.
- The reason given for a refused probe is the likely one where it is marked H.
- The gates were not run.
