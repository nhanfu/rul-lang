# Rux proofs: one plan for mathematical proofs and business proofs

Status: plan. No code in this document. Each phase is gated; decisions are listed in section 7 for approval.
This plan replaces `biz/spec/k0-prop-and-certificate.md` and the proof parts of `selfhost/design/rux-types.md`.
Those documents keep their own content and point here for the proof layers.

## 1. The three layers and what is shared

| Layer | What it is | Where it lives | Business words? |
|---|---|---|---|
| L: language | `requires`, `ensures`, `invariant`, `result`, `pure fn` | rux core (`selfhost/rux.rux`) | no |
| K: kernel | propositions (data), proof objects (data), a checker per rule | rux core (`selfhost/proof/`) | no |
| M: math library | lemmas and their proofs as proof objects (sums, induction, linear arithmetic) | `packages/math/` | no |
| B: domain | ledger model, REQ-001..003 as contracts, domain lemmas | repo `biz`, depends on L, K, M | yes |

Shared between all proofs (so it is designed once): the proposition format, the proof-object format, the
checker dispatch, the obligation format from L. Separate: anything with a business word.

Rule: core (L, K) never mentions a domain. The math library never mentions a domain. Biz uses only the public
names of L, K, M. A change to a lower layer is a new decision in this document, not a silent edit.

## 2. Language features (L)

```rux
pure fn min2(a: i64, b: i64) -> i64 {
  if a < b { return a }
  return b
}

fn withdraw(bal: i64, amt: i64) -> i64
  requires 0 <= amt
  ensures result >= 0
{
  if amt > bal { return bal }      # refused: balance kept
  return bal - amt
}

fn sum_to(n: i64) -> i64
  requires 0 <= n
  ensures 2 * result == n * (n + 1)
{
  var s = 0
  var i = 0
  while i < n @bound(1000) invariant 2 * s == i * (i + 1) {
    i = i + 1
    s = s + i
  }
  return s
}
```

- `requires e`: checked on entry. `ensures e`: checked before every `return`; `result` is the returned value.
- `invariant e` on a `while`: holds before the loop, after each iteration.
- `pure fn`: may call only pure functions; reads regions but writes none. Contract expressions may call only pure functions.
- Semantics in v1: each contract compiles to a runtime check that traps on failure (exit code fixed in the spec). The same
  expression is also an obligation for K. A program with a failing contract never silently continues.
- Open syntax question (decision D-P5 below): `result` and `old(x)`. v1 has `result`, no `old`.

Lowering, for the record: a contract is a guard, `If !e Trap End`, at the point it applies. No new Rul opcode.

## 3. Kernel (K)

### 3.1 Propositions (data, no recursion in the type)
Pools of terms and propositions (as in the K0 example). Atoms: `=`, `<`, `<=` over linear integer terms. Connectives:
`and`, `or`, `not`, `implies`. Quantifiers only bounded: `forall i in 0..n` with `n` a term. Unbounded quantifiers are
not in the kernel; induction (3.3) covers unbounded naturals.

### 3.2 Proof objects and rules (one checker per rule; each rule is small and has mutants)
- R1 `linear`: Farkas certificate for linear arithmetic (coefficients, non-negative; the sum must reduce to a contradiction).
- R2 `refl` / `subst`: equality by substitution of equal terms.
- R3 `induct`: induction over naturals: base case proof object, step proof object with the hypothesis as an assumption.
- R4 `bounded_forall`: a `forall i in 0..n` proved from the body for an arbitrary `i`.
- R5 `and_intro`, `implies_intro`, `case`: propositional glue.

Every proof object is data, stored in fixed-size regions (rux-types phase 1). The kernel does not search: it checks.

### 3.3 Trusted base
The kernel is the only trusted part of the proof system. It is small by rule (target: under 600 lines of Rux). Each rule has
a valid-proof test and mutants that must be rejected. A bug in a rule is a bug in the trusted base, so the rule list is
closed: adding a rule is a decision here.

## 4. Obligations (from L to K)

- Straight-line code: `ensures` after the body, with `wp` (weakest precondition) computed through assignments and `if`.
- `while` with `invariant` and `@bound(N)`: three obligations: invariant holds on entry, is preserved by the body (with the loop
  condition as assumption), and `ensures` follows on exit.
- Calls: the callee's `requires` at the call site, and the callee's `ensures` as an assumption after it.
- The generator is a Rux program in the core. Its output is a list of (proposition, proof object) pairs; a missing proof is an error.

## 5. Math library (M)

- `packages/math/`: lemmas with their proof objects, e.g. the closed form of a sum (`sum_to`), divisibility by a constant,
  monotonicity of bounded sums.
- Each lemma is a proposition plus a proof object checked by K. A lemma without a proof object is not in the library.
- No business words. No dependency on biz.

## 6. Business (B) and how it uses the rest

- `biz` (separate repo) holds the ledger model, REQ-001..003, and the assumptions A-001..A-006.
- `post` is written in Rux with `requires` and `ensures` that state REQ-001 (no negative balance) and REQ-002 (conservation per currency).
- Conservation uses an `M` lemma (sums). Atomicity (REQ-003) is a state-machine invariant: proved by finite enumeration up to a bound (the bound is written in the
  requirement) plus an `induct` object for the unbounded case.
- Business requirements are never proved by a rule outside the list in 3.2.

## 7. Decisions (recommended; each needs approval before its phase starts)

- D-P1. Contracts are runtime checks in v1 and obligations for K in v2. Reason: the runtime check works before any proof rule exists.
- D-P2. Kernel rules are closed (R1 to R5). New rules need a decision here.
- D-P3. Quantifiers are bounded in the kernel; unbounded natural quantification is only via R3 induction.
- D-P4. Kernel and language features live in the rux core; the math library and biz live outside it.
- D-P5. v1 has `result` but no `old(x)`. `old` is added only with a test that needs it.
- D-P6. Contract expressions call only `pure fn`. `pure` is checked by the compiler, not by the kernel.
- D-P7. Records (rux-types D-T1) are not required by this plan. Add them only if the wp generator or the ledger code cannot be read without them.

- D-P8. Executable in tests (decided by the user, 2026-12-22). Two parts:
  (a) Contracts (`requires`, `ensures`, `invariant`) are runtime checks in test builds and in release builds in v1.
      Release checks stay on for business safety. Their cost is measured by a benchmark gate before any release-build
      check is removed (see section 8, L2).
  (b) Certificates are checked by the kernel as a test step: a wrong certificate makes the test red. The check runs
      with the normal test runner (`check_*.sh` style), not as a separate tool.
  Scope of this decision: L1 and K1 only. It does not claim that any requirement is proved; a passing test is evidence,
  a checked certificate is proof for the stated rules only.
  Precondition: the blockers from the Opus review (rule closure, cycle check, the
  select/store and ite rules, old) must be decided before a certificate for a business requirement is accepted.

- D-P9. Out-of-range index is a compile error (decided by the user, 2026-12-22).
  Scope: every region or fixed-array index `R[e]` in a `.rux` program, constant or not.
  Rule: the compiler generates `0 <= e < N` for each access and tries to discharge it with the kernel rules, using
  the facts in scope (`requires`, loop guards, invariants, earlier assignments). If the obligation is not discharged,
  the compile fails. No fallback to a run-time trap for this case.
  The run-time bounds check stays in the Rul output as a second line of defence; D-P9 does not remove it.
  Message format (proposed, not implemented):
      error: index `i` may be out of range for `tab` (length 8)
        --> main.rux:4:3
         | cannot show 0 <= i < 8
         = help: add a guard `if i < 8 { ... }` or `requires 0 <= i && i < 8`
  Constant index past N keeps the A3 message (`index 4 is past the end of the array`).
  Precondition: K1 (R1, R4), the select/store rule and the call-site obligation (see below) exist. Until then the
  rule is not enabled.
  Compatibility: programs already in the frozen corpus are `.rul` and are not affected. Any `.rux` program that uses
  a variable index without a proof will fail to compile once D-P9 is on; each such program is listed in the gate
  before the switch, and its source is fixed (not the golden) in the same change.
  Gate G9: a red test per case (guard too weak, loop bound off by one, parameter without `requires`, call site
  passing an out-of-range value), and the existing `check_rux` passes after the source fixes.

- D-P10. Own kernel, plus an intermediate obligation format (decided by the user, 2026-12-22; the user rejected
  Lean as kernel for now and asked for one more layer between the compiler and the kernel).
  Layers, from the source down:
  1. `rux` front end: reads contracts, loops, regions, calls. Generates obligations. No proof search here.
  2. Obligation IR (`.oblig`, text): one line per obligation with its hypotheses and its goal, in the closed rule set
     R1-R8 (and R9 when added). The IR is the only thing the kernel reads. It carries no Rux syntax.
  3. Kernel: checks each IR entry against the closed rules. It does not read Rux source or the IR producer.
  Why: the producer (wp generator) and the checker (kernel) can be tested separately; a bug in the producer shows up
  as a wrong IR entry, which the kernel rejects or which a mutant test catches.
  Not decided here: any external prover (Lean or other) as kernel. Lean stays a test tool, not a trusted step.
  Not decided here: compiling Mathlib to `.rl`. Mathlib needs Lean's elaborator, tactics and typeclass resolution,
  and `.rl` carries programs, not proof terms. Scope is limited to the finite lemma set of `packages/math` (M layer).
  Gate G10: the IR format has a parser and a printer; round trip is byte-identical on the corpus of D-P9 and K1
  examples; the kernel rejects each mutated IR entry (goal changed, hypothesis dropped, rule swapped).

## 8. Phases and gates

- **L2. Benchmark gate for contract overhead (D-P8a).** Measure `debit` with and without contracts on a 16-slot array
  and a larger one. Gate: the decision to keep release checks is recorded with the numbers. Depends on L1.

Each step: red tests first, then the change, then gates. A step that breaks an existing test stops.

- **L1. Contract syntax and runtime checks (D-P8a).** Red tests: `req_ok` (exit 3), `req_fail` (trap, exit fixed in the spec), `ens_fail`, `inv_fail`, `err_pure_call` (compile error), `err_result_outside_ensures` (compile error). Gate: all pass; `check_rux` zero failures; existing gates unchanged. Depends on: nothing.
- **K1. Kernel rule R1 (linear) and propositions (checked in tests, D-P8b).** Red tests: a valid Farkas certificate accepted; a wrong coefficient rejected (mutant); a negative coefficient rejected. Gate: as above, plus the rule's mutants. Depends on: K0 approval.
- **K2. Rules R2 and R5 (equality, propositional glue).** Same pattern. Depends on K1.
- **K3. Rule R3 (induction) and R4 (bounded forall).** Depends on K2.
- **V1. Obligations for straight-line code and `if`.** Gate: `ensures` obligations for the examples above are generated and checked. Depends on K1 and L1.
- **V2. Obligations for `while` with `invariant` and `@bound`.** Gate: `sum_to` is proved (K3 needed for the `2 * s == i * (i + 1)` step, or R1 if linear enough). Depends on V1 and K3.
- **M1. `packages/math/` with `sum_to` and two more lemmas.** Depends on V2.
- **B1. `biz`: `post` with REQ-001 and REQ-002 as contracts; runtime checks first, obligations when V1 and V2 are done.** Depends on L1 (runtime) and M1 (obligations).
- **B2. REQ-003 by finite enumeration and `induct`.** Depends on K3 and B1.

## 9. Dependencies on work already in progress

- rux-types phase 1 (done, merged): used by K (propositions and proof objects as pools and fixed arrays).
- rux-safety-fixes (in progress): the constant-index rule for fixed arrays. K needs it, so K1 waits for it.
- biz repo (local draft): its K0 spec becomes section 3 of this plan; the draft file is superseded, not deleted, until K1 starts.

## 10. What is not verified

- Syntax of `requires`/`ensures`/`invariant` on aarch64, macOS, Windows (only x86_64 Linux is gated).
- Performance of runtime checks (none measured).
- Whether R1 to R5 are sufficient for REQ-003 (decided in B2; may need a new rule, which is a decision in section 7).
- Anything beyond linear arithmetic, induction over naturals, and bounded quantifiers is out of scope for this plan.
