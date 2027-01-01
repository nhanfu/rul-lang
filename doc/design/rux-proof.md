# Rux proofs: one plan for mathematical proofs and business proofs

Status: plan. No code in this document. Each phase is gated; decisions are listed in section 7 for approval.
This plan replaces `biz/spec/k0-prop-and-certificate.md` and the proof parts of `doc/design/rux-types.md`.
Those documents keep their own content and point here for the proof layers.

## 1. The three layers and what is shared

| Layer | What it is | Where it lives | Business words? |
|---|---|---|---|
| L: language | `requires`, `ensures`, `invariant`, `result`, `pure fn` | rux core (`rux/rux.rux`) | no |
| K: kernel | propositions (data), proof objects (data), a checker per rule | rux core (`rux/proof/`) | no |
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
     Trust (D-M17, run 2): a certificate is a conditional proof. Each program hypothesis is a tagged `hyp` line (`req`,
     `inv`, `guard`, `ssa`, `cell`); the kernel refuses an untagged one and prints the open ones as `assume` lines.
     The kernel checks the rules; it does not check that a tagged hypothesis is a fact of the program. That is the
     producer's job, and the tag shows what each conclusion rests on.
  Why: the producer (wp generator) and the checker (kernel) can be tested separately; a bug in the producer shows up
  as a wrong IR entry, which the kernel rejects or which a mutant test catches.
  Not decided here: any external prover (Lean or other) as kernel. Lean stays a test tool, not a trusted step.
  Not decided here: compiling Mathlib to `.rl`. Mathlib needs Lean's elaborator, tactics and typeclass resolution,
  and `.rl` carries programs, not proof terms. Scope is limited to the finite lemma set of `packages/math` (M layer).
  Gate G10: the IR format has a parser and a printer; round trip is byte-identical on the corpus of D-P9 and K1
  examples; the kernel rejects each mutated IR entry (goal changed, hypothesis dropped, rule swapped).

- D-M1. First proof slice: pipeline and scope (decided while implementing; the user asked for the slice on 2026-12-22).
  The slice proves that every region index of a few opt-in `.rux` programs is in bounds (D-P9, 0 <= e < N), and that an
  out-of-range program is refused. Pipeline: `rux NAME.rux --oblig` (the front end, layer 1, writes `.oblig`); the kernel
  `rux/proof/oblig.rux` (layer 3) reads it; `rux/check_proof.sh` runs both over `rux/tests/proof`.
  `check_rux.sh` is unchanged: it runs `rux` only, and the proof tests need the kernel. The D-P9 switch is per program
  (the programs of the slice), not global: a global switch needs the list of every corpus program with an unproven index
  and its source fix, which is a separate step. Why: keeps the bootstrap, the corpus and every gate number unchanged.
  How to apply: a program joins the slice by being added to `rux/tests/proof` with `NAME.out` (proved) or `NAME.err`
  (refused). Do not add a global check without the list of programs first.

- D-M2. Obligation IR v1 (`.oblig`, text, the only input of the kernel). Each obligation is 6 fixed lines plus hypotheses
  and one rule line, in this order: `obligation N` (N counts from 1), `at FILE:LINE:COL`, `what TEXT`, `note TEXT`,
  `help TEXT`, `hyp LIN` (zero or more), `goal LIN`, `rule R1 C1 .. CK` or `rule R4 VAR HI BODY`. A linear form LIN is
  terms separated by one space: `COEF*NAME` or an integer; names match `[A-Za-z_$#][A-Za-z0-9_$#]*`, the constant comes last,
  names are sorted bytewise and not repeated, zero coefficients and a zero constant are omitted, and the empty form is `0`.
  A LIN is an integer expression, read as `LIN >= 0` for hyp and goal. Integers have |x| <= 2^24 and a LIN has at most 8
  terms. Why: one canonical text makes the round trip (`oblig --print` reproduces the file) a real test, and the bound
  keeps every product and sum of the kernel far from i64 overflow, so a bad input cannot fake a contradiction.
  The kernel refuses a non-canonical LIN instead of normalising it. How to apply: the generator prints canonical text;
  the kernel is the only reader. The format is written down in `rux/proof/README.md`.

- D-M3. Rule R1 (linear arithmetic over the integers, with tightening). For hypotheses h_1..h_H and the goal g, the
  kernel uses the negated goal -g-1 >= 0 and tightens each atom: with g_a the gcd of its variable coefficients,
  the atom becomes (coefficients / g_a) and the constant floor(c / g_a) (valid because the left side is an integer).
  The certificate has H+1 natural numbers (at most 2^24): one per hypothesis, then one for the negated goal. It is
  accepted when the weighted sum has no variable and a negative constant. Why: that is the Farkas check over the integers
  and nothing else. The search for the certificate is in the generator, which is outside the trusted base; a wrong or
  missing certificate is refused. How to apply: the generator searches coefficients in {0,1}; a richer search is a
  generator change only.

- D-M4. Rule R4 (bounded forall, fresh variable). `rule R4 VAR HI BODY` on an obligation with goal G and hypotheses H
  claims: for every VAR with 0 <= VAR < HI, G holds. Accepted when VAR occurs in neither H nor HI, BODY is an earlier
  obligation (BODY < N, so there are no cycles) that the kernel has accepted, its goal equals G, its hypotheses contain
  every hypothesis of H, `1*VAR` (the side condition 0 <= VAR) and `HI - 1 - VAR` (the side condition VAR < HI).
  Why: the side conditions are what makes the body hold for every value in range; each one has a mutant.
  The rule has no producer in this slice (no `forall` syntax yet): it is tested only through the IR (`ir/forall.oblig`,
  `mutants/drop_side_r4`, `mutants/cyclic_r4`).
  R6 (select/store, read after write): first decided here as "not in the slice" (no program needed it). Superseded by
  D-M12, which implements read after write for the equal-index case in the generator.

- D-M5. Facts the generator uses, and what is sound. Facts in scope: the `requires` of the function (split at `&&`); the
  conditions of enclosing `while` loops and `if` branches (the negation for an `else`, for comparisons only); the
  `invariant` of enclosing loops. Each `var`/`let` and assignment makes a new symbol `NAME#V` (SSA) with an equality as
  two hypotheses. A value the generator cannot write as a linear form is an opaque symbol `$V` with no fact. Variables
  assigned in a loop body are replaced by fresh symbols at the loop head, and after an `if` by fresh symbols when a
  branch assigns them. Each loop invariant atom gives two obligations: on entry, and after the body (preservation).
  An invariant is assumed only because these obligations are checked. Why: an invariant that is assumed without its
  preservation proof is unsound (a body can set i to 100 and the invariant still be assumed). Dropping a fact is always
  sound; adding one is not, so every construct the generator does not model is dropped or made opaque.
  A `requires` on the entry function is refused: no caller can prove it and its runtime check is L1 (not in this slice).
  How to apply: a new construct first gets a red test in `rux/tests/proof`.

- D-M6. Arithmetic is over the mathematical integers. The i64 wrap-around of `+`, `-`, `*` is not modelled. A program
  whose index arithmetic may overflow is therefore not proved: this is a known gap, not a claim. It is listed in
  section 10. How to apply: before a proof of an index that involves arithmetic on large values, model the wrap-around
  as an obligation of its own (a new decision), never as an assumption. (Partly decided by D-M14.)

- D-M7. `requires` and `invariant` are parsed by every `rux` run and ignored by lowering: no runtime check is emitted
  (L1 is not done). Why: the proofs of the slice cover every call site of the proven programs, so the runtime check
  adds nothing to them, and the check itself is a separate step (D-P8a, L1). How to apply: L1 adds `If !e Trap End`
  for each contract; until then a contract is a proof obligation only.

- D-M8. An index with `@bound(N)` (`R[e] @bound(N)`) is not an obligation of the pipeline: vfy already checks its mask
  proof (rux-types W4). Why: no double check, and the existing check stays the one that proves it. How to apply: a
  program in the slice that uses `@bound` on an access is accepted by the pipeline for that access only.

- D-M9. The generator is a separate pass in `rux.rux`: mode `--oblig` (flag `K_OBL`, mode 4) runs `lower_all` as before
  and then `oblig_all`, which walks the AST and writes the `.oblig` text to stdout. Lowering, vfy and x64 are not
  changed. `requires` clauses are stored per function in `r_ob` (OB_REQ), and an `invariant` on a `while` in its A_E
  slot (A_D is the label slot). Facts are linear rows of `r_ob` (OB_LIN); symbols are named in `r_nm`. Why: every
  existing gate stays a byte-identical check. How to apply: a new construct goes into `oblig_*`/`ob_*` as a case that
  either writes a fact the generator can justify or refuses with `failt` (never silently drops a check).

- D-M10. Regions added to `rux.rux`: `r_ob` (slot 15, OB_TOT entries) and `r_nm` (slot 16, NM_CAP bytes); NREGIONS 14 to 17.
  Why: the generator needs a fixed table of rows and names, as the rest of the compiler does. How to apply: the sizes
  are constants at the top of the generator block; raise them with a test that hits the limit, not by guessing.

- D-M11. Size of the proof files, as found on 2026-12-22. `rux/proof/oblig.rux` has 1131 lines: over the 600-line
  design target of section 3.3 and under the 5000-line limit of the brief. `rux/rux.rux` has about 13,860 lines
  (12,550 before this slice): it was already over the 5000-line limit before this slice. Splitting it is a separate step
  (not done here, reported). How to apply: the generator block is the one to move first (it has no dependency on the
  parser other than the AST layout).
  Open exception (run 2, decided by the user): `rux/rux.rux` is now 14,263 lines, over the 5000-line limit of the
  brief. It is not split in this run. The exception stays open until the generator block is moved out; the gate
  numbers do not change because of the split, so it is a separate, reviewed step.

- D-M12. Read after write on regions (R6 step, decided 2026-12-22; supersedes the R6 note of D-M4). Examples:
  `rux/tests/proof/ok_debit.rux` (an account id stored in a region and read back as an index: proved) and
  `ok_encode.rux` (a code word written and read back as an index into a table: proved). Refusals: `bad_r6_other_cell`
  (another index), `bad_r6_branch` and `bad_r6_else` (a store in one branch), `bad_r6_call` (a call in between),
  `bad_r6_loop` (a store in the loop body seen at the head). Decision: a store `R[e] = v` records the cell (R, row of e,
  row of v) in a table of the generator (OB_CELL, 64 cells). A read `R[e]` gets the row of v when the latest cell of R
  has the same index row (same terms, same order, same constant), else an opaque value. The table is cleared at the
  start of each function, at every call, at the head of each loop and after its body, and after each branch of an
  `if`; a full table is cleared (a fact dropped). A compound store (`+=`) records an opaque value.
  Why not a kernel rule: the read needs a region-version term in the IR (a new IR version, a new closed rule and its
  mutants) for no example beyond equal indexes. Trust: the cell is a fact the generator writes, the same kind of fact
  as the SSA equalities of D-M5. Note: D-P10 says the kernel is the only trusted part, but hyps are not checked by the
  kernel; this is already so for every fact of D-M5. Decision needed from the user: check each hyp by a rule, or
  accept the generator's facts as trusted (see section 10). How to apply: a new fact kind goes into the same table
  discipline (clear at every point where the table could be wrong) and gets a bad_* test that breaks if that clear is
  removed (mutation checked for loop head, call, and both branch boundaries).
- D-M13. Fixed-array length used the token index (found by test `bad_len_token`, fixed in this step). `parse_array`
  keeps the token of the length `N`, not its value, and `ob_index` used that token index as the length. For
  `arena tab: [i64; 4]` the token index of `4` is 8, so `tab[k]` under `requires k < 8` was accepted: an out-of-range
  access proved. The existing test `bad_index_guard` passed only because its length 8 equalled that token index.
  Fix: `ob_len` reads the value of the token (`tkint`) and refuses (K_OB_E8) when the token is not an integer or
  the two bounds differ. How to apply: a value taken from a token is always read with `tkint`; the test names the
  bug, so the same mistake fails a test.

- D-M14. Wrap-around of `+`, `-`, `*` and unary `-` (D-M6 decided; the user did not specify it, so the simplest sound
  option was chosen). An operation gives its integer fact only when both operands are shown to lie in
  [-2^24, 2^24] (`ob_fits`): a constant by its value, a form by two certificates from the facts in scope. Then
  |a + b| <= 2^25 and |a * c| <= 2^48 cannot leave i64, so the integer fact is the real one. The bounds are written
  as obligations (kind 5) and the kernel checks them. Otherwise the result is an opaque value (no fact): dropping a
  fact is always sound, so this costs precision, not soundness, and no program is refused for it. Why this option:
  the IR bounds integers to 2^24 (D-M2), so a bound such as 2^63 cannot be written in an obligation; the bound
  2^24 on the operands is the largest the IR can state. Tests: `ok_overflow` (proved, the bound comes from the
  requires), `bad_overflow` (refused: a requires with no upper bound made the branch contradict the integer fact).
  Mutation check: `ob_fits` always 1 makes the kernel refuse the bounds obligations (message kind 5).
  Scope: requires and invariants keep the integer meaning (G_OBMATH, `ob_cond_math`): the callee's requires is an
  integer claim that every call site proves, and an invariant is an integer claim proved by its preservation
  obligations. At run time (L1) the same expressions wrap, so a contract whose arithmetic can overflow is not
  shown equal to its runtime check: this is in section 10. Division, modulo and products of two variables stay
  opaque (as before). How to apply: a new arithmetic operator takes ob_arith (or ob_arith_mul) and its site.
  The counts of `ok_debit`, `ok_encode` and `ok_sum` changed (14, 10, 8) because the bounds are now obligations.
  Limit: ob_cert searches at most 13 hyps (14 with the goal) in the last 64 facts; a form past that is opaque.

- D-M15. `forall` syntax and the R4 producer (decided here; the plan asked for the syntax, the producer is the
  smallest use that makes R4 a tested rule). Syntax: `forall i in 0..N: body`, in a contract only (requires or
  invariant). `forall` is a word only in a contract followed by a name and `in`; elsewhere it is an identifier, so no
  program breaks. The range starts at 0 (R4 needs 0 <= VAR < HI). The body is one comparison in `<`, `<=`, `>`, `>=`
  (anything else is refused, K_FA_E3). Where it is used: a `requires` at a call site gives two obligations: the body
  for a fresh symbol v with the facts 0 <= v and HI - 1 - v >= 0 (kind 6, checked by R1), then the forall itself with
  rule `R4 v HI BODY` (kind 7), which the kernel checks against the body. In the callee the forall gives no fact
  (dropped, sound). A forall in an invariant is refused (K_OB_E2). Test: `ok_forall` (proved 2), `bad_forall`
  (refused at the call: `fill(9)` with body `i < 8`). The node is E_FORALL = 44. Why the body is a comparison: one
  goal per R4 obligation, and the kernel's goal is one linear form. How to apply: a conjunction in the body gives one
  forall per conjunct; a forall in an invariant needs its own decision (preservation of a forall).

- D-M16. Failed contract stops the program with exit 71 (decided by the user, brief of 2026-12-22, run 2). A failed
  `requires`, `ensures` or `invariant` calls `sys_exit(71)` and stops (fail-stop). Exit 70 stays for a real `LoopBound`
  (the backend's `@bound` check). Why not `AssertContract` (opcode 0x40): it traps with 70 and checks only that an f64
  is finite, so it cannot carry a contract. Why not the `@bound(1)` loop trick: it reuses 70 and hides the cause.
  How to apply: the lowering emits `If !e` / `_ = SysExit <code>` / `End` (an `If` on the negated mask). No ISA change.
  The cap: the exit needs `CAP_STDIO`, so the compiler asks for it (`need_cap`) in every program with a runtime
  check. A proof source that had `cap NONE` and contracts got `cap STDIO` (13 files of `rux/tests/proof`; their
  `.oblig` and `.out` are unchanged). Gate: a red test per contract kind expects the fail code (`contract_req_fail`,
  `contract_ens_fail`, `contract_inv_fail`); a loop-bound test still expects 70.
  AMENDED (run 2, found while implementing): code 71 is NOT possible. `SysExit` clamps the user code to 0..=63
  (`doc/rul_spec_v1.md` 0x78: `sys_exit(71)` exits with 63, measured), and 70..=76 are frozen ISA trap codes
  (`doc/rul_spec_v1.md` 259), so 71 needs an ISA change, which D-M16 forbids. Provisional choice: 63, the largest
  user code, distinct from 70 and from every trap code. It is one constant (`K_CK_SYS` in `rux/rux.rux`).
  Open for the user: keep 63 (it can clash with a program's own `sys_exit(63)`), or change the frozen spec to give
  contract failures a code of their own. Until then the tests expect 63.

- D-M17. Trust model of certificates: a certificate is a conditional proof (decided by the user, run 2). Every
  hypothesis that comes from the program (`requires`, loop `invariant`, loop or `if` guard, an assignment equality,
  a region cell of D-M12) is written into `.oblig` with a source tag: `hyp TAG LIN`, TAG one word from the closed
  list `req inv guard ssa cell`. The kernel accepts a line with no tag, or with a tag outside the list, as a refusal.
  A `requires` of a function becomes a call-site obligation, emitted by the generator at every call of that function
  (`ob_call_reqs`). A hypothesis still open at the top level (a `req` or `inv` that no obligation of the program
  discharges) is printed by the kernel as `assume TAG LIN`, so the output lists what the proof assumes.
  Why: a proof of `ensures` or of an index is only as good as its hypotheses; the tags make the trust visible in the
  output instead of hiding it in the generator. Changes: D-P10 wording (below) and the goldens of `.oblig` (the
  format changes, so every golden is regenerated from the generator and reviewed; no golden is edited by hand).
  How to apply: a new hypothesis source gets its own tag in the closed list (a decision). Gate: a mutant that drops a
  call-site obligation makes the program fail to compile (the generator checks that each call of a function with
  `requires` has its obligation before it writes the file), plus the existing `bad_call_site` test.
  STATUS (run 3): done for the tags and the listing. `hyp TAG LIN` is in the IR (tags req, inv, guard, ssa, cell; any
  other word, or no tag, is a malformed file: `hypothesis has no known source tag`). The generator sets the tag at each
  source: `requires` req; invariant at entry and preservation inv; `if` and loop guards guard; `forall` binder guard;
  `let`, `var` and assignment ssa; the cell tag exists in the IR but no fact of the generator uses it (a region read
  gives the stored row, no fact). A fact with no tag is an internal error (K_OB_E10), not a silent default.
  DECISION (run 3, taken by the lead's rule "simplest option that keeps the TCB small"): the kernel prints
  `assume TAG LIN` for each DISTINCT hyp tagged req or inv of an accepted obligation (distinct = same tag and same
  canonical form; a hash table keeps this linear). It lists every such hyp, including one another obligation
  discharges (a call-site obligation has the caller's names, an invariant's entry and preservation have different SSA
  versions), so the listing is a superset of the undischarged hyps. Why: the kernel cannot match a discharge across
  functions; a superset is visible and safe, a subset would hide an assumption. The `.out` goldens of the five proof
  programs with requires or invariants changed to add these lines (generated by the kernel and reviewed by hand).
  DONE (run 4, D-M26): the self-check and its mutant test (see D-M26).

- D-M18. Unfold rule for spec functions (decided by the user, run 2; implemented later, not blocking). A spec fn is
  structural recursion on `Nat` with explicit base cases. The new rule R9 `unfold` instantiates the defining equation
  for a term `k+2` with `0 <= k`. It is added to the closed rule list of D-P2 by this entry, with its own valid-proof
  test and mutants (wrong equation, side condition dropped). It is needed by V2 (`fib_iter`) and is done after the
  other phases; V2 does not wait for it. Why: the plan's `fib` example needs the recursion and no other rule gives it.

- D-M19. Rules R2, R3 and R5 of the kernel (K2, K3; the lead decided the open blockers of run 3, the simplest
  sound option is taken). Each is an IR rule line with its own accepted and mutant tests (`rux/tests/proof/accept`,
  `mutants/r2_*`, `r3_*`, `r5_*`). The rule list is still closed: R1 to R5 here, R9 (D-M18) is the only one planned.
  - R2 `rule R2 I J K BODY` (equality substitution). I and J are hyp numbers (1-based), K a signed integer, BODY an
    obligation number. Accepted when hyp I is X >= 0 and hyp J is -X >= 0 (so I + J is identically zero), BODY is an
    earlier accepted obligation whose hyps are all hyps of this one, and goal - goal(BODY) - K * X is identically zero.
    Then goal = goal(BODY) >= 0 under the hyps. Why not a separate `refl`: reflexivity is R1 (the goal is a constant
    or a hyp). How to apply: a producer uses R2 to reuse an accepted fact under an equality of terms.
  - R3 `rule R3 VAR BASE STEP` (induction over the naturals). Claim: for every VAR >= 0, the hyps imply the goal G.
    Accepted when VAR is in no hyp of this obligation, BASE (goal G - a*VAR, where a is the coefficient of VAR in G)
    and STEP (goal G + a) are earlier accepted obligations, BASE's hyps are hyps of this one, and STEP's hyps contain
    every hyp of this one, the induction hypothesis G itself, and `1*VAR` (VAR >= 0). Why: the step is checked for an
    arbitrary VAR, so the claim holds for every natural by induction. Unbounded forms are not in the kernel (D-P3).
  - R5 `rule R5 LIN B1 B2` (case split on the integer atom c = LIN): either c >= 0 or -c - 1 >= 0 (integers). Accepted
    when B1 and B2 are earlier accepted obligations with the goal of this one, B1's hyps are hyps of this one or c, and
    B2's hyps are hyps of this one or -c - 1. Why not `and_intro` and `implies_intro` as rules: a conjunction in a goal
    is two obligations, a conjunction in a hyp is two hyp lines, and an implication with a linear goal is a hyp line.
    The propositional glue the IR can state is therefore the case split, so R5 is the case rule only. This is a
    decision that changes D-P2 wording: R5 means `case`, the other two names are not rules.
  - Exact sums: R2, R3 and R5 test equality of forms with exact integer sums (no gcd tightening, which is only sound
    for the Farkas test of R1). How to apply: a new equality check uses the same helpers, never addatom.
  - Not done here: producers for R2, R3, R5. The `sum_to` step `2 * s == i * (i + 1)` is not linear (a product of
    two variables is opaque in the generator), so V2 needs R3 with a producer; that is the next step of V2.
  - Tests: 3 accepted obligations (`r2_subst`, `r3_induct`, `r5_case`) and 9 refusals (one per rule and per way to
    break it: a non-negation pair, a wrong K, a body hyp that is not in the obligation, a missing induction hypothesis,
    a wrong base, the VAR in a hyp, a missing VAR >= 0, a wrong branch hyp, an extra branch hyp).

- D-M20. Ensures at a return, and the path fact after an `if` that returns (V1, run 3; the simplest sound option).
  Each atom of an `ensures` is an obligation of kind 8 at every `return e` of the function, with `result` replaced by the
  row of `e` (the generator's `G_OBRES`/`G_OBRR` binding in `ob_name`). The facts in scope are its hyps. A `return`
  without a value in a function with ensures is refused (K_OB_E12); a forall in an ensures is refused (K_OB_E13); an
  ensures whose atom gives no fact is refused (K_OB_E14), so no ensures is silently dropped. Message: "ensures may not
  hold at this return". Path fact: when the then branch of an `if` without `else` ends in a `return`, the statement after
  the `if` is reached only through the negated condition, so that fact stays in the stack (`ob_ends_ret`). Why: without it
  `if n > 1000 { return 1000 } return n` could not prove `n <= 1000`. Open (not done, a decision): a call does not assume
  the callee's ensures after it. That needs a new hyp tag (its source is the callee's contract, not a req or inv), which
  is a change to the closed tag list of D-M17, so it waits for the user. Tests: `ok_ensures`, `ok_ensures_if` (proved),
  `bad_ensures` (refused at the return, exact text).

- D-M21. Products of forms: monomial atoms, expansion by definitions, and a wider certificate search (run 4).
  A product of two forms with variables is a polynomial. Each monomial of two symbols is an atom of its own (kind 4,
  named `mono<id>#`, one symbol per pair, found by its pair of ids). The kernel reads a monomial as an ordinary name:
  no new rule (D-P2 stays closed). Before the product each form is expanded: a symbol whose SSA equality (`let`, `var`
  or an assignment with a linear value) is known is replaced by that value (table OB_DEF), up to depth 6, so the
  monomials are over the symbols at the start of the chain. A product with more than 8 terms is opaque.
  Why: the step of a loop invariant `2*s == i*(i+1)` is a linear identity over the atoms only when the monomial of the
  new `i` is written in the old `i`; without the expansion the two monomials are unrelated atoms.
  Soundness: an SSA definition is an equality of the program, immutable, valid in the scope where its symbol exists
  (a branch-local symbol is not used after its branch). The expansion is used only inside a product, so no linear
  form, no existing `.oblig` and no existing `.out` changed (the 49 tests of run 3 are unchanged).
  Bounds: in normal mode both operands are shown within 2^24 (`ob_fits`) as before, and their bound obligations are
  written only when the product is produced. In contract mode (G_OBMATH) the integer meaning is kept, no bound.
  Certificate search (D-M3 extended): when no 0/1 certificate exists, `ob_cert` tries coefficients {0, 1, 2} for at
  most 12 rows (base-3 code; the printed digits are the coefficients). Why: a goal `2*s >= 0` needs coefficient 2 on
  `s >= 0`, and the tightening of R1 does not give it. The kernel already accepts any natural coefficient; only the
  generator's search is wider. How to apply: a wider search is a generator change; the kernel is not touched.
  Tests: `ok_square` (`let y = x + 1; return y * y` with `ensures result == x*x + 2*x + 1`: proved 10, the `assume` lines
  list the two requires), `bad_square` (`... + 2` at the end: refused at the return). Mutant: expansion depth 0 makes
  `ok_square` refused, so the test depends on the expansion.
  NOT DONE (blocked, decisions for the user; V2 `sum_to` and M1 wait for them):
  (a) the closed form at the exit of `while i < n` needs `i == n` at exit: the exit value of `i` is only pinned by two
      inequalities (`i >= n` from the guard, `i <= n` from an invariant), and a monomial in `i` cannot be rewritten
      as one in `n` without a product of an equality with a term (not R2, whose multiplier is an integer). A new
      closed rule or a pinned-variable substitution is a decision.
  (b) an invariant with a variable bound (`s <= 1000 * i`) needs the coefficient 1000 at the entry (i = 0 is known
      only as an equality): the search is {0, 1, 2}. A richer search is an open decision (cost: the search is
      exponential in the rows).
  (c) the loop test of the closed form (`ok_sum_to`, with the bounds it needs for `fits`) was written and removed:
      it failed for reasons (a) and (b); it is not in the tree.

- D-M26. Self-check of the call-site obligations (run 4, closes the open part of D-M17). `ob_call_reqs` counts the
  facts of each requires of the callee (`want`) and the obligations it emits (`got`); when they differ the generator
  stops with K_OB_E15 ("internal: a call does not have the obligation of each of its requires (self-check)"). The
  mutant test in `rux/check_proof.sh`: a copy of `rux/rux.rux` whose loop of `ob_call_reqs` starts at
  `mark + 1` is compiled by the bootstrap steps (rux, asm, vfy, x64) and must refuse `ok_encode` with the self-check
  text; the real generator must accept it. Why: a call without its obligation is the one way a proof could use a
  requires it never checked, and the count is independent of the loop that emits. How to apply: a new emission for a
  requires must go through the same counter, or the self-check fails. Gate: proof 53/0 (51 + 2 selfcheck).

- D-M27. Relevance selection of the facts of a certificate (run 4; closes the 13-hypothesis limit of D-M14 for the
  common case). Before run 4 `ob_cert` searched every fact in scope and refused the search above 13 facts, so a
  function with a few lets (two facts each) proved nothing. Now, when more than 13 facts are in scope and the
  obligation is not an R4 one, `ob_select(goal)` keeps at most 13 facts: those sharing a symbol with the goal, then
  those sharing a symbol with a kept fact, three passes, most recent first. The kept facts are printed as the `hyp`
  lines and the certificate has one coefficient per kept hyp; the rest are dropped. Why: dropping a fact is always
  sound (D-M5), and the kernel checks the printed obligation only, so no kernel rule changes. With at most 13 facts in
  scope nothing changes (the selection is off), so every existing `.oblig` and `.out` is unchanged (the 55 proof tests
  of run 4 pass with their goldens). How to apply: a relevance filter is a generator change; an obligation that needs a
  fact outside the selection is refused (sound), not proved wrongly. Tests: `ok_select` (nine lets, then the bound of
  `x` is selected for `x + 1` to fit 2^24: proved 6, the `assume` lines list the two requires), `bad_select` (no upper
  bound on `x`: refused at the return). Mutant: selection off (threshold 1000) makes `ok_select` refused.
  Limit: at most 13 facts are kept; a goal that needs two groups of facts that share no symbol with the goal is refused.

- D-M22. Spec functions and the unfold rule R9 (run 4): NOT IMPLEMENTED in this run. Why not: it is a language
  feature (a `spec fn` form: parser, no code generation, a compile error when a normal body calls it, calls allowed only in
  contracts) plus a new kernel rule, and the rule needs a decision first: where the defining equation comes from. Option A:
  the generator reads the spec body and tags the instance `F(k+2) = F(k+1) + F(k)` with a new source tag (a change to the
  closed tag list of D-M17, a decision). Option B (D-M18 as written): the IR carries the equation of each spec fn and the
  kernel checks the instance; a closed rule with mutants (wrong equation, side condition dropped). Recommended: B, because
  it keeps the body out of the trusted part. Needed by V2 (`fib_iter`) and M1 (fib monotone). Not started: no `spec` word
  in `rux/rux.rux`.
- D-M23. M1, `packages/math` (run 4): NOT STARTED, blocked. The package holds only the lemmas the examples use:
  `sum_to` closed form (blocked by D-M21 (a) and (b)) and `fib` monotone (blocked by D-M22). A lemma without its
  certificate is not added (section 5), so nothing is written for it.
- D-M24. Business B2 (run 4, in repo `biz`, branch `rux-proof-b2` from `rux-proof-b1`, local only; no remote): REQ-003 as
  a state transition for 1 to 4 legs (`src/ok_post_tx.rux` proved; `src/bad_post_tx_step.rux` refused at preservation;
  `src/check_proof.sh`). Decisions: the bound 4 is a finite enumeration written in the requires; the R3 producer (induction
  over an unbounded number of legs) is NOT written: the loop-invariant obligations cover the bounded case, and the
  unbounded case stays open. A-005 and A-006 are hypotheses in the spec text, not `requires` (the kernel lists what a
  proof rests on). Spec: `spec/b2-state-transitions.md` in biz.
- D-M25. G9, the D-P9 switch for every `.rux` program (run 4): NOT SWITCHED, blocked. The pre-switch list
  (`doc/design/d-p9-list.txt`) counts 387 files: 146 get obligations (25 of them refused by the kernel, 13 of which
  are intended refusals in `rux/tests/proof`), and 241 get none (63 regions without a fixed length, 17 statements or
  expressions outside the slice, 13 undeclared index regions, and others). A global switch would refuse every one of the
  241 and the 12 non-test refusals, so `check_rux` could not stay green without rewriting about 250 sources (not
  goldens). That is a separate step with a decision on the slice's scope (section 11).

- D-M31. G9 scope: the proof_index switch (run 5; decides the scope of D-M25 without a global switch). A program opts in
  with its first line `# proof_index`. Under the switch the generator (`rux NAME.rux --oblig`) refuses an index
  obligation (`0 <= i < N`) for which its own certificate search finds nothing: a compile error (K_OB_E16, the message
  names the index token), so the kernel is not asked. A program without the header is unchanged: the kernel decides, as before.
  Only the accepting proof examples opt in (the 11 `ok_*.rux` of `rux/tests/proof`); the bad programs keep their
  `.err` (their line numbers are in the goldens, so a header line would change them). The corpus, `check_rux` and the other
  gates are unchanged (check_rux 240/0). Why: D-P9 says "the compile fails when the obligation is not discharged"; the
  global switch needs the 241 unmodelled programs fixed first (D-M25), so the switch is per program and opt-in.
  How to apply: a proof program that indexes a region adds `# proof_index` as its first line. A refusal under the switch is
  sound but may be false, because the search is limited (at most 13 facts, D-M27; at most 14 rows, 3^12 for coefficients
  {0,1,2}, D-M21). Test kind: `NAME.gerr` = the generator's stderr when it refuses (check_proof.sh). Gate: the mutant
  whose check is off (`r_globals[G_OBPI] == 9`) writes the obligations of `bad_proof_index.rux` and the kernel refuses them.
  Result: check_proof 55/0 -> 57/0 (`bad_proof_index` and the switch mutant).

- D-M28. Spec fn, option B (run 5). A `spec fn` is compiled to nothing: a call of it is refused in a body (`K_SPEC_E2`,
  rux.rux) and allowed in a contract, where it is an atom `app$N` of the proof. The IR carries the equation of each spec fn
  (`spec NAME C1 C2 C0 V0 V1`: f(n) = C1 f(n-1) + C2 f(n-2) + C0 for n >= 2, f(0) = V0, f(1) = V1) and the same equation
  from the source (`src ...`). The kernel checks the two lines are equal (E_SRC), so a wrong equation in the IR is refused
  by the source check, and a wrong recurrence is refused by R9. The app atoms are `app NAME FUN LIN` (the argument LIN).
  R9 (kernel, `parse_r9`): base `f(c) = V` for c = 0 or 1; congruence (two atoms of one fn with args X and X: hyps X >= 0,
  -X >= 0); recurrence (`f(L+2) = C1 f(L+1) + C2 f(L) + C0` for a fact L >= 0). R9 is R1 with two more derived facts
  (the unfolding), not a trusted rule: the kernel repeats the sum. Generator (rux.rux, `--oblig`): spec records from the
  body (`spec_extract`, the shape `if n == 0 { return a }`, `if n == 1 { return b }`, `return` a combination of f(n-1), f(n-2)),
  app atoms in contracts (`spec_atom_idx`), R9 candidates when R1 has no certificate (`ob_r9_try`), the declarations in the header.
  Gates: kernel tests `accept/spec_base`, `spec_fib_step`, `spec_cong` accepted; mutants `spec_wrong_rec`, `spec_src_mismatch`,
  `spec_no_side`, `spec_app_gap`, `spec_cong_args` refused; `bad_spec_call.rerr` (a spec call in a body). The gate
  `ok_fib_iter` is NOT met (BLOCKED, see section 13): `fib_iter` needs |fib(i)| <= 2^24 in the kernel (`ob_fits`, the proof
  slice's bound), which no fact gives; the sum a + b is then opaque. Bound lemmas (fib monotone or bounded for 0 <= n <= 20)
  come with D-M30. Also open: the generator's R9 window is the last 11 facts; the side facts of an invariant may be earlier
  (needs a relevance selection by symbol, as `ob_select`). `bad_fib_iter` is not written (it would pass trivially until the ok case works).
- D-M29. sum_to (run 5): BLOCKED, a decision for the user. The strengthened invariant `2*s == i*(i+1)` is linear over the
  monomial atoms (D-M21), but the exit step needs `i*i == n*n` from `i == n`, which is not linear: R2 substitutes an atom
  for an atom (`i` for `n`), it cannot rewrite a monomial `i*i` (the atom of `i*i`) in `n`. The fallback `n <= 1000` does not
  help: R1 cannot derive `i*i - n*n == 0` from `i - n == 0`. Options: (a) a new rule R10 (substitution under a monomial,
  checked by the kernel as `poly(i) - poly(n) = (i - n) * q` with q a small polynomial); (b) state the exit as `2*s == n*(n+1)`
  and prove `i*(i+1) == n*(n+1)` from `i == n` with a rule that substitutes in a monomial (the same as (a)).
  Not implemented in run 5.
- D-M30. M1 lemmas in packages/math: NOT STARTED. Red test first (the brief). Depends on D-M28 (the spec fn) and D-M29
  (sum closed form); a fib bound lemma (fib(n) <= 6765 for 0 <= n <= 20) is the input `ok_fib_iter` needs (section 13).
- D-M32. R2 substitutes inside products (run 6, D-M29 option (b)). Kernel part DONE (commit 55ab655), generator producer OPEN.
  The IR has a declaration `mono NAME A B` (NAME = A * B, after the app lines, before the obligations). R2 `rule R2 I J K BODY`
  keeps its check (goal(o) - goal(BODY) - K*X = 0 identically), and BODY's hyps may now be images of hyps of o under the
  substitution A := B given by the hyp I: X = 1*A - 1*B (no constant). The image renames A to B in linear terms, and a
  monomial whose pair contains A is renamed to the declared monomial of the renamed pair (undeclared: refused). Why: a
  monomial `i*i` is an atom of its own (D-M21), so `i == n` gives no relation between `i*i` and `n*n` without renaming
  inside the product; this is the smallest change that keeps the rule set (no new rule number, the same R2 check).
  Trust: the pair of a declaration is the generator's claim, the same trust as the product expansion (D-M21); the kernel
  only renames with it. How to apply: a generator that writes an R2 must emit the `mono` lines of the monomials it uses and
  emit BODY as an obligation before o. Gate: `accept/sum_exit` accepted (the loop exit of sum_to, hand-written IR: two
  obligations); mutants `sum_exit_nomono` (BODY's monomial not renamed), `sum_exit_const` (wrong constant in the invariant),
  `sum_exit_undeclared` (renamed monomial not declared) refused; check_proof builds a kernel whose sig never renames a
  monomial and requires it to refuse `sum_exit` (the mutant of the brief). NOT MET: `ok_sum_to` through the generator
  (the program `rux/proof/pending/ok_sum_to.rux`). Two gaps, both in the generator: (1) the fits of `s + i` (ob_fits)
  need bounds on `s` derived by R1 from the invariant, and with n <= 1000 those derivations need coefficients of 20 to 2000,
  while the certificate search takes coefficients in {0, 1, 2} (D-M21); (2) the producer of R2 and of BODY is not written.
  Decision for the user: a wider certificate search (an LP over the facts, or coefficients up to the constants) or a
  smaller domain for the example (n <= 10 keeps the coefficients small, not tried).
- D-M33. Fib bounds, the lemmas fib_nonneg and fib_mono (run 6): BLOCKED, a decision for the user. Why: R3 has one induction
  hypothesis (the goal of the obligation). Nonnegativity of fib needs two: fib(k) >= 0 and fib(k+1) >= 0 give fib(k+2) >= 0,
  and no single linear goal G(n) makes the step closed (`fib(n) >= 0` alone is not inductive; `fib(n) + fib(n+1) >= 0` is not
  either). An upper bound by a linear invariant is impossible too (fib grows exponentially, and a linear bound on a and b
  is not preserved by the step). So `ok_fib_iter` (|fib(i)| <= 2^24 for the sum a + b) has no certificate in this rule set.
  Options: (a) R3 takes a pair of goals with a shared induction (a rule-shape change; recommended: the TCB grows by one
  check), (b) state the fib bound as an assumption of the program (`requires` on fib values; not sound for a user who
  calls it with other values, so not recommended), (c) drop the bound for the test and keep the spec fn example only.
  Not implemented. The gate `ok_fib_iter` stays NOT MET; `bad_fib_iter` not written.
- D-M34. R9 facts by relation (run 6, D-M28 open item): DONE in the generator (commit pending in run 6). The window of R9 was
  the last 11 facts; now `ob_select_x` (ob_select with an extra row) takes, from the last 64 facts, at most 13 facts sharing a
  symbol with the goal or with the extra row (the argument form L of the side fact L >= 0 for the recurrence, X for the
  congruence), transitively, as ob_select does. The R9 certificate has up to 16 rows (13 facts, 3 derived). The congruence
  finds its hyps X >= 0 and -X >= 0 in the selection. A failed attempt restores the selection of the obligation.
  Bug found on the way and fixed (D-M34 fix): a spec call in a callee's requires, evaluated at a call site, had the callee's
  placeholders in its argument; the atom was declared with a nameless symbol and the kernel refused the file (`bad term in
  linear form`). Now such a call is opaque at the call site (sound: no fact); the fix to substitute the argument of the atom
  at the call site is open. Gate: `ok_r9_window` accepted (a loop-free R9 test: the side fact `0 <= n` is a requires before
  thirteen lets; the recurrence is a requires `a == fib(n + 2) - fib(n + 1)`; `main` does not call `pick`, see the bug above);
  the mutant with the relation filter off (`if 1 == 1`) does not prove it (check_proof). NOT MET: `ok_fib_iter` (needs D-M33).
  Also: the window of the congruence is the selection too (the old contiguous window is gone).
- D-M35. Pair induction (run 7, brief run7, option (a) of D-M33). DONE in the kernel (`rux/proof/oblig.rux`, `pair` line
  and `rule R3 VAR B S PB PS`, function `ob::r3p`); the generator has NO producer for it (open). Why: the nonnegativity and
  the monotonicity of fib need two hypotheses at once (fib(k) >= 0 and fib(k+1) >= 0 give fib(k+2) >= 0), and no single
  linear goal is inductive (D-M33). The kernel proves G and its partner H in one induction, simultaneously: the bases are
  G(0) and H(0), the steps are G(VAR+1) and H(VAR+1) with both G(VAR) and H(VAR) as hyps (sound: the simultaneous induction
  of two claims). The substitution VAR := VAR+1 (or 0) is done in the terms and in the arguments of the app atoms; an app
  at the new argument must be declared (else refused), and an argument that holds an app atom is refused (its value could
  depend on VAR in a way the check does not follow). The fix found on the way: `ob::less` returns 1 for two equal names,
  so the ids are compared first (a loop without this check never ends and traps 71).
  R9 base (D-M28) now takes several app atoms with constant argument in one goal (`rule R9 A` followed by 2k+1 coefficients):
  F(1) - F(0) >= 0 needs both values in one obligation, and the old base took one atom. Why not two base obligations: a
  rule can use only its own hyps, and an obligation's facts are not passed to the next one.
  Gates: packages/math/fib_nonneg and fib_mono accepted (`proved 5` each, with the assume lines of the induction hypotheses,
  D-M17); seven refusal mutants in `mutants/` (fib_pair_drop_second_hyp: the second hypothesis is dropped from the step, the
  brief's mutant; fib_pair_step_no_partner; fib_pair_wrong_rec: fib(k+2) = fib(k+1) - fib(k); fib_pair_wrong_partner;
  fib_pair_step_shift: the step claims G(VAR+2); fib_mono_drop_partner; fib_mono_no_pair_line).
  NOT MET: `ok_fib_iter` (the gate of D-M33). Two blockers, and the second one is not a generator gap: (1) the generator has no
  producer for R3 pair and for the R9 congruence at the entry of the loop (`a == fib(i)` with i = 0 from SSA); (2) `ob_fits`
  (D-M6) needs BOTH bounds 2^24 - row >= 0 and row + 2^24 >= 0 of the sum a + b, where a = fib(i) and b = fib(i+1) have a
  VARIABLE index i. Nonnegativity and monotonicity give no upper bound. A linear upper bound on fib(k) for every k >= 0 is
  impossible (fib grows exponentially: a linear bound a*k + b with the step fib(k+2) <= bound(k+2) holds only for k <= 1 when b >= 0). An exponential bound (a second spec fn
  pw with pw(k+1) = 2 pw(k)) gives fib(k) <= pw(k) by the pair rule, but pw(i) <= 2^24 for the variable i <= 20 is not
  uniform in k, and its constant value needs 20 unfoldings (one R9 certificate carries at most 3 derived facts). So a
  decision is needed: (a) a bounded-domain fact per spec value, produced by a chain of lemma obligations (a finite table of
  fib(0..20), R9 per value, the bound by R2 on a fixed index) plus a case split over i (R5), or (b) state the bound of the
  loop as a requires of the example (not sound for other callers), or (c) keep the example to a fixed domain. Not decided
  in run 7; recorded for the user. `bad_fib_iter` (wrong recurrence) is covered at the lemma level by fib_pair_wrong_rec.
  How to apply: write a lemma as a certificate file in packages/math (D-M36); each `pair` obligation needs its base and step
  obligations earlier in the file, and each step lists the induction hypotheses as hyps (tag inv, listed by assume).
- D-M36. `packages/math/` layout (run 7). Flat: `packages/math/README.md` (with the line `lemmas: NAME...`) and, per lemma,
  `NAME.oblig` (the certificate, the kernel's IR) and `NAME.out` (its expected stdout). `rux/check_proof.sh` checks each
  listed lemma (kernel accepts, stdout = NAME.out, canonical round trip) and refuses a `.oblig` that is not listed. Red test
  first: the README listed fib_nonneg and fib_mono with no files, so check_proof failed on both (commit 3480205). Why: the
  lemma of a package must be checked by the kernel like any proof, with a name a reader finds. Certificates are hand-written
  in run 7: no generator producer exists for the pair (D-M35). Trust: the `spec` and `src` lines of a certificate are checked
  against each other only; that they equal the spec fn of the source is the producer's claim (open, as in D-M28). Open lemmas:
  the closed form of sum_to (needs the loop, see D-M37 and section 15) and a bound of fib (see D-M35). How to apply: add the
  certificate and its .out, then list the name in the `lemmas:` line.
- D-M37. Coefficient search of the generator (run 7, the sum_to block). DONE, narrower than the brief: a third pass of
  `ob_cert` takes coefficients in {0, ..., 16} (base 17) for at most 4 rows (17^4 vectors); the search still stops at 14 rows
  (D-M14), and the base-2 and base-3 passes are unchanged. The certificate digits are printed as decimal (`rx::putn`), which
  is the same text for 0, 1, 2. Why not all rows: 17^m vectors for m up to 14 are not searchable (17^12 is 5.8e14), so a
  larger range needs a linear-programming search (open, the brief's "LP" item). The brief said {0..16} "covers sum_to": that
  is wrong. sum_to needs coefficients 20 to 2000 for n <= 1000 (D-M32), and `pending/ok_sum_to.rux` is still refused (7
  obligations: the loop invariant preservation and the ensures). Gates: `ok_coef5` (a certificate with coefficient 5 on the
  fact x >= 0: 5x <= y gives y >= 0) accepted, `bad_coef17` (coefficient 17) refused. How to apply: a larger coefficient is
  a new search (LP over the facts, open), not a larger constant in this loop.
- D-M38. Exit code of a failed contract (D-M16 amended, run 7): KEEP 63. Conflict, recorded, not changed: a failed contract
  and a program's own `sys_exit(63)` exit with the same code, and the test suite cannot tell them apart. The ISA is frozen:
  `SysExit` clamps to 0..63 (so 71 is impossible), and 70..76 are trap codes. Measured again in run 7: `sys_exit(70)` exits
  with 63 too. Why not change now: the ISA is frozen by D-M16, and a new code for contracts is an ISA or spec change, a
  decision for the user. How to apply: until the user decides, a test that expects 63 for a contract failure cannot prove
  that the contract failed; the `assume`/refusal text is the only other evidence.

- D-M39. `Fin N` parameter type (run 8, D-P11, brief run8 step 1). DONE. Syntax: a parameter `x: Fin N`, N an integer
  literal with 1 <= N <= 16777216 (the proof slice bound, D-M6). At run time x is an i64, as before: the parser stores N in
  the parameter node (A_B), and Rul and the code generator do not change. Why: the proof of 0 <= x < N is made where the
  value is passed (the call site), so a read `R[x]` needs no obligation of its own; no generic parameter, no kernel change.
  Rules: (1) the body gets two facts for x, tagged req like a requires: x >= 0 and N - 1 - x >= 0 (`ob_fin_facts`). A read
  R[x] still writes its two index obligations, and the kernel discharges them from these facts; a region shorter than N is
  refused (`bad_fin_len`). (2) A call writes two obligations of kind 9 for each Fin argument (`ob_call_fin`): a >= 0 and
  N - 1 - a >= 0; the refusal reads "call to `f` may not pass an argument in range of `Fin N`". (3) The facts are about the
  value the parameter had at entry (SSA): a copy moved out of range is an index like any other (`bad_fin_assign`). (4) Fin
  elsewhere (a let, a var, a region element, a return type) is refused by the parser (`bad_fin_let`). A parameter of the
  entry function is refused by the parser already ("the `entry fn` takes no parameters"), so no check of it is needed.
  Limits: the obligations of the body are written when the program is proved (--oblig); a plain build has no check, as for a
  requires without the proof. This is not a memory-safety hole: a read of a region is still bounds-checked by vfy. The
  `assume req` lines of the kernel output list the two facts of each Fin parameter (they are checked at the call sites).
  Not done (open): a Fin value made by a let (the construction site would be the let: a rule for the annotation), and a
  generic N (D-P12). Tests: `ok_fin` (kernel: proved 12); refused at the call site: `bad_fin_call` (constant 8),
  `bad_fin_var` (an argument with only `0 <= k`); `bad_fin_len`; `bad_fin_assign`; `bad_fin_let` (rux); self-checks in
  check_proof: a generator without `ob_call_fin` accepts `bad_fin_call`; a generator without `ob_fin_facts` does not prove
  `ok_fin`. How to apply: a function with a Fin parameter needs its call sites to prove the bound (a requires of the caller or
  a guard); write the index of a Fin value without a check.
- D-M40. R2 producer (run 8, brief item 4; D-M32 gap 2). BLOCKED for the gate; producer built, not committed. Rule: when the
  R1 and R9 certificates of an obligation fail, look for two selected hyps X >= 0 and -X >= 0 with X = A - B (exactly two
  terms, coefficients 1 and -1, no constant). Write the images of the other selected hyps under A := B (monomials that
  contain A are renamed through `mono` lines), check the body with R1 (nothing is written before the check), then write the
  body and the obligation `rule R2 I J 0 BODY`. The producer fires: on `ok_sum_to` (n <= 10) it writes one R2 and the
  `mono` lines; the kernel accepts those, and the refused count of that run is 1 (the others are accepted). Gate NOT MET: `ok_sum_to` still fails
  because (a) the one remaining obligation (preservation of `2 * s == i * (i + 1)`) has 14 rows, and the base-3 search of
  R1 is limited to 12 rows (D-M37); raising the limit to 14 rows does not prove it either (15 s, refused); (b) the exit goal
  `result == n * n` with `return i * i` cannot be proved by R2: the kernel checks goal(o) - goal(BODY) - K * X = 0 on linear
  forms, so a renamed monomial in the goal (mono(i,i) to mono(n,n)) is not a multiple of X. Closing (b) is a kernel change
  (a monomial equality rule), so it needs a decision (D-M41 candidate). The producer is saved as a patch outside the repo
  (not committed: the brief asks for red tests before code, and no test of it is green yet). How to apply: R2 is sound only
  for goals that are linear in the symbols; do not use it for a goal with a monomial in A.
- D-M41. Blocker, item 2 (R3 pair producer and R9 congruence at loop entry, gate `ok_fib_iter`): NOT MET. The kernel
  rules D-M35 have no producer: (a) at loop entry the R9 certificate derives facts only from atoms in the goal, and the
  constant atom fib(0) of `a == fib(i)` at i = 0 is not in the goal; (b) a proven universal lemma (fib_nonneg, fib_mono) cannot
  be used as a hypothesis at a variable index (R4/R5 do not instantiate); (c) the overflow obligations of `a + b` need bounds
  at a variable index, so they need (b). Options for the user: a new instantiation rule (a kernel change, a TCB decision), or
  a different invariant that uses only constant indexes. Not decided in this run.
- D-M42. Deviation, item 3 (fib upper bound at a variable index, `fib(90)` literal in requires): infeasible as written. fib(90)
  = 2880067194370816120, far above the 2^24 bound on constants and forms (ob_fits, D-M6), so the fib(90) literal cannot be
  a constant of the proof. For n <= 33, fib(34) = 5702887 fits, but the gate still needs the consumer of D-M41. Recorded as a
  deviation; the bound is not written. How to apply: do not write a fib bound above 2^24 in requires; use fib_mono with a
  bound that fits.
- D-M43. Item 4 (sum_to, n <= 10, R2 producer): PARTLY DONE. The sum_to example with n <= 10 is written
  (`pending/ok_sum_to.rux` is unchanged); its gate is not met, see D-M40 (a) and (b). The red tests for the gate
  (`bad_sum_to` refused) are not written in this run, because the accepted side is not met yet.
- D-M44. Item 5 (exit code 63 of a failed contract, D-M38): kept, no change. Conflict recorded here only: the ISA is frozen, so
  the code 63 stays; a decision for the user (D-M38 open item 4).
- D-M45. Item 6 (`rux/rux.rux` size, D-M11): the exception is kept; the file is not split in this run.

- D-M46. Fail exit is its own opcode (decided by the user, 2026-12-23; amends D-M16 and D-M38). New opcode `FailExit`,
  number 0x93: the next free value after `FfiCall` 0x92, the highest in use (the table 0x01..0x92 has no free number
  above 0x92; 0x93 is the first value after the socket, epoll, channel, task and FFI ranges). It takes no operand
  (`in_a = in_b = 0`, `proof_idx = 0`), needs no capability, ends the program with exit code 63, and has bottom
  typestate like `SysExit`. `SysExit` (0x78) is unchanged: every user exit still needs `CAP_STDIO`. Why: a program
  under `cap NONE` with a `requires` could not stop on a failed contract, so `vfy` refused it (attack test
  `ok_02_param_req`); the user exit and the failure exit are different things. How to apply: `rx::ck_cond` emits
  `_ = FailExit` for `requires`, `ensures` and `invariant` (loop invariants and loop bounds written as contracts) and no
  longer asks for `CAP_STDIO`. `vfy` maps 0x93 with no capability and refuses an operand; `x64` and `aarch64` emit
  `exit_group(63)` (Windows: `ExitProcess(63)`); `tier0` stops with 63; `asm` and `asm/opcodes.txt` name it. The exit
  code 63 still equals a user `sys_exit(63)` (D-M38): the conflict is not solved, only the capability is. Gates: attack
  `ok_02_param_req` accepted (value 0), `trap_failexit_01_req_nocap` exits 63 under `cap NONE`; vfy rux mutants
  `failexit_nocap` accepted and `sysexit_nocap` refused (`MissingCapability { required: 256, actual: 0 }`);
  `tests/rux/contract_nocap_fail` (exit 63). Not done, open: (1) the spec says a binary that uses a post-v1.0 opcode must
  raise the minor version byte of the header; `asm` still writes minor 0 and `vfy` does not require 1, because `link` and
  the reader also read that byte (decision for the user). (2) The Lean semantics in `lean-proof` is outside this repo and
  has no `FailExit` yet. (3) `opt` does not treat `FailExit` as an early exit in its loop shape (`OP_SYSEXIT` only); this
  only loses an optimisation. (4) 13 proof sources keep `cap STDIO` added by D-M16; they now draw the warning "cap is
  wider than needed" (two of them, `bad_ctr_ifv` and `bad_nl_oob`, were changed back to `cap NONE` because the warning
  changed their expected generator text).

- D-P11. Value-dependent types, first step: `Fin N` (decided by the user, 2026-12-22, "ok theo bạn").
  `Fin N` is a type whose values are proven to satisfy `0 <= i < N` at construction. A read `R[i]` of type `Fin N`
  needs no extra obligation. This moves the D-P9 obligation to the point where the value is made, and adds no
  generic parameter. Kernel: no change beyond the rules already in R1-R9.
  Gate: a program using `Fin N` as an index passes; a `Fin N` made from an unproven value is refused at the
  construction site; a mutant that accepts it is refused.
- D-P12. `Vec<T, n>` (length in the type) is an OPEN item, not scheduled. It needs generic parameters with values and
  arithmetic on them (`n + m`) in the type checker. It does not need closures (those belong to `flat_map`-style
  code, a separate feature). Revisit when a business requirement needs a list whose length is a type.
- D-P13. Rul does not change for D-P11 or D-P12. Types are checked in Rux and erased in lowering, as the existing
  fixed arrays are (`len N`, `RegionIndexInBounds`). A change to Rul (carrying type certificates in `.rl`, so vfy
  rechecks them) is out of scope until an independent check of types is required.

## 8. Phases and gates

- **L2. Benchmark gate for contract overhead (D-P8a).** Measure `debit` with and without contracts on a 16-slot array
  and a larger one. Gate: the decision to keep release checks is recorded with the numbers. Depends on L1.
  STATUS (run 2): measured with `rux/proof/bench_l2.sh 7` (16,000,000 debit calls per run; median of 7 runs; both
  builds exit 0). N=16: 204 ms with contracts, 117 ms without (+74%). N=4096: 193 ms with, 100 ms without (+93%).
  About 5 ns per call of `debit` (3 requires, 1 ensures, 2 invariant checks per inner iteration, measured on a trivial body).
  Decision (D-P8a holds): release checks stay on in v1. The numbers are the record; a hot path that needs them off is a
  new decision for the user, not a silent removal.

Each step: red tests first, then the change, then gates. A step that breaks an existing test stops.

- **L1. Contract syntax and runtime checks (D-P8a).** Red tests: `req_ok` (exit 3), `req_fail` (trap, exit fixed in the spec), `ens_fail`, `inv_fail`, `err_pure_call` (compile error), `err_result_outside_ensures` (compile error). Gate: all pass; `check_rux` zero failures; existing gates unchanged. Depends on: nothing.
  STATUS (run 2): done. `check_rux` 239/0 (the 10 contract tests and `contract_loop_bound_fail` included); every
  other gate unchanged (numbers in the run 2 report). Exit code of a failed contract: 63 provisional (D-M16 AMENDED,
  needs the user). `pure fn` (D-P6) is parsed only before `fn`; `forall` at run time is two checks at i = 0 and
  i = N-1 (linear bodies only, see `ck_lin`); an index, a call that is not pure, or a `result` outside an ensures is
  a compile error.
- **K1. Kernel rule R1 (linear) and propositions (checked in tests, D-P8b).** Red tests: a valid Farkas certificate accepted; a wrong coefficient rejected (mutant); a negative coefficient rejected. Gate: as above, plus the rule's mutants. Depends on: K0 approval.
- **K2. Rules R2 and R5 (equality, propositional glue).** Same pattern. Depends on K1.
- **K3. Rule R3 (induction) and R4 (bounded forall).** Depends on K2.
- **V1. Obligations for straight-line code and `if`.** Gate: `ensures` obligations for the examples above are generated and checked. Depends on K1 and L1.
  STATUS (run 3): done for `ensures` at `return` (D-M20): `ok_ensures`, `ok_ensures_if` proved, `bad_ensures` refused. The example
  `withdraw` of section 2 is NOT proved: `return bal` needs `0 <= bal`, which its requires does not give (a real gap in the example:
  a negative balance breaks the ensures at run time too). Callee ensures after a call: not done (D-M20, open decision).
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
- The i64 wrap-around (D-M6, D-M14): an operation's integer fact is written only when its operands are shown within 2^24. Contracts (requires, invariants) keep the integer meaning, so a contract whose arithmetic can wrap at run time is not shown to match its runtime check; L1 must either bound those operands or check the arithmetic with the wrap. Also: `ob_cert` searches at most 13 hyps, so a long function loses facts (opaque, sound).
- Run-time contracts (L1): a failed contract exits 63, not 71 (D-M16 AMENDED: SysExit clamps to 0..63). A program's own
  `sys_exit(63)` looks the same; the test suite cannot tell them apart. A `requires` or `invariant` whose arithmetic
  wraps at run time is checked with the wrap while the proof keeps the integer meaning (the gap above). A `forall`
  at run time relies on linearity of its body (checked by `ck_lin`), not on the kernel.
- The first slice has no `forall` producer, no select/store (R6), no `old()`, `ite`, quantifier over records, contracts on calls through the function table, or `ensures`; these are K1 items left out of the slice (see D-M4).

## 11. Status after run 3 and what blocks the rest

Run 3 (decided by the lead, see the brief). Gates after each commit: check_proof, check_rux, vfy, x64, cli, summary,
bench, tier0, tier0_f64, bootstrap, all green with the baseline numbers (proof grows from 25 to 49).

- K2, K3 (R2, R3, R5 in the kernel, D-M19): done. One accepted test and mutants per rule. No producer yet.
- D-M17 (source tags, `assume`): done, except the generator self-check for a dropped call-site obligation (its mutant
  test is not written; see the D-M17 status).
- D-M18 (unfold rule R9 for spec fns): NOT STARTED. Blocker: Rux has no `spec fn` syntax, so there is nothing to unfold.
  Adding it is a language feature (parser, lowering, its obligation), a decision for the user.
- V1 (ensures at return, D-M20): done. Callee ensures after a call: done (D-P83, hyp tag `ens`).
- V2 (debit, encode/decode, fib_iter, sum_to as certificates with mutants): partly.
  - debit and encode/decode: proved (`ok_debit`, `ok_encode`), with refusals for a weaker invariant and a weaker requires
    (`bad_debit_inv`, `bad_encode_req`). Done.
  - sum_to: BLOCKED. `2 * s == i * (i + 1)` is not linear (a product of two variables is opaque), and R3 has no producer
    that writes the induction over `i`. The kernel is linear over the integers (D-P2, D-M2), so a polynomial step needs a
    new closed rule (ring normalisation), a decision for the user.
  - fib_iter: BLOCKED by D-M18 (no spec fn).
- M1 (`packages/math`, finite lemma set): NOT STARTED, after V2 by the plan. The business conservation lemma is linear
  and could be the first entry; a decision on the package layout is needed first.
- B1 (biz, rux-proof-b1): verified by the lead's rule with this branch's tools: `src/check.sh` pass=3 fail=0 (ok_ledger exit
  0, bad_conservation and bad_overdraft exit 63). Not changed in run 3.
- B2 core framework (Init, Step, Inv; obligation Inv and Step give Inv'): tests added: `ok_trans` proved;
  `bad_trans_step` refused at the preservation, `bad_trans_init` refused at the entry. The framework is the loop
  invariant obligations of the generator (no new mechanism).
- B2 in biz (rux-proof-b2, REQ-003 by finite enumeration and induction): NOT STARTED. Blockers: the induction over the number
  of legs needs the R3 producer (not written), the enumeration bound is a business decision (assumptions A-005, A-006 not
  read in this run), and no biz branch rux-proof-b2 is created.
- G9 (D-P9 on for .rux programs): NOT SWITCHED. The pre-switch list is in `doc/design/d-p9-list.txt`: of 387 .rux
  files, 241 get no obligations at all (63 regions without a fixed length, 17 statements not in the slice, 13 undeclared
  index regions, and others), and 25 are refused by the kernel: 13 proof tests that must be refused, and 12 others. Of the 12, 7 have
  index obligations (`rux/tests/rux/arith.rux`, `effects.rux`, `index_mask.rux`, `arr_index_rw.rux`,
  `task_stress_chan.rux`, `tools/bench/rul50/ref/RUL50-32.rux`, `rux/port_check/import_effects/link_lib.rux`) and 5 have
  only contract obligations (`rux/tests/rux/contract_*.rux`; `contract_ens_ok.rux` is a passing run-time test that the
  proof refuses, because its ensures has no certificate: a run-time check is not a proof). Turning it on needs a decision on the
  scope: the slice only, or every program (then the generator must model the whole language).
- G10 (IR parser and printer for the D-M17 format; round trip; kernel mutants): done for the format: round trip for
  `ir/`, `accept/`; mutants for a changed goal (`flip_goal`), a dropped hyp (`drop_hyp`), a swapped rule (`rule_swapped`),
  an untagged and an unknown tag (`untagged_hyp`, `unknown_tag`), a non-canonical form, a negative certificate.
- L1, L2: done in runs 1 and 2 (no change in run 3).

Known limits found in run 3 (not fixed; each is a decision or a later step):
- The certificate search of the generator takes at most 13 hyps (`ob_cert`, D-M14): a function with more facts in
  scope proves nothing, silently (refused). The fix is a relevance filter (facts that share names with the goal, up to 13)
  and a certificate that maps the selected coefficients back to the printed hyps. Not done: it changes how the mask is printed.
- An integer fact of `s + 1` needs both bounds of `s` within 2^24 from the facts in scope (D-M14). An unbounded counter
  (`while true` with `s = s + 1`) has no fact, so its invariant is not preserved. The test `ok_trans` bounds `n <= 100`.
- The `assume` listing shows every req and inv hyp (D-M17 decision), so a loop invariant is listed as an assumption
  although its entry and preservation obligations discharge it.
- The exit code of a failed contract is 63 (D-M16 AMENDED). A program's own `sys_exit(63)` gives the same code.
- `rux/rux.rux` is over 5000 lines (14,559+), the open exception of D-M11, not split in this run.

## 12. Status after run 4 (brief run4: D-M21 to D-M27)

Gates after the last commit of run 4 (real numbers): check_proof 55/0 (run 3: 49), check_rux 240/0, check_vfy corpus
217/0 diff, mutants 684/0, rux mutants 4/0, check_x64 291 same, fixpoint ok, check_cli 115 same, check_summary 1069 same,
check_bench 83 same, tier0 30/0, tier0_f64 20/0, bootstrap stage 2 == stage 3. The five proof programs of run 3 keep
their `.out` (no change; the run added only `ok_square`, `bad_square`, `ok_select`, `bad_select`).

- D-P9 / G9: NOT SWITCHED (D-M25, blocked).
- D-M18 / spec fn: NOT STARTED (D-M22, a decision on the trust of the unfold equation first).
- V2: debit, encode/decode proved (run 3). `sum_to` is still NOT proved. D-M21 gives the monomial atoms, the expansion by
  definitions and the 0/1/2 search; two blockers remain, both decisions: (a) the exit value `i == n` of the loop is pinned by
  two inequalities and a monomial in `i` cannot be rewritten in `n` (no rule for it); (b) the entry of a bound such as
  `s <= 1000 * i` needs coefficient 1000, the search is {0, 1, 2}.
- M1: NOT STARTED (D-M23), blocked by V2 and D-M22.
- B1 (biz, rux-proof-b1): unchanged by run 4 (its gate is `src/check.sh`: pass=3 with the staged binaries).
- B2: core framework (run 3) plus biz B2 (D-M24, run 4, branch rux-proof-b2): proof gate 2/0, runtime gate 5/0 in biz
  (`src/check.sh`, B1 and B2 together).
- Limits closed in run 4: the 13-hypothesis search limit (D-M27; the selection keeps the relevant facts); the call-site
  self-check (D-M26).
- Limits still open: the exit code of a failed contract is 63, which a program's own `sys_exit(63)` shares (D-M16
  amended; a decision for the user, the ISA is frozen). `rux/rux.rux` is over 5000 lines (D-M11, not split).

## 13. Status after run 5 (brief run5: D-M28 to D-M31)

Gates after the run-5 changes (real numbers): check_proof 66/0 (run 4: 55), check_rux 240/0, check_vfy corpus 217/0 diff,
mutants 684/0, rux mutants 4/0, check_x64 291 same, fixpoint ok (318470 bytes), check_cli 115 same, check_summary 1069 same,
check_bench 83 same, tier0 30/0, tier0_f64 20/0, bootstrap stage 2 == stage 3. The check_summary stderr lines ("cannot open
packages/tls/tls.rul", "stdlib/vec.rul", "packages/ws_frame") are older than run 5 and do not change the counts.

- D-M31 (proof_index switch): DONE, committed 3084a46.
- D-M28 (spec fn): PARTLY DONE. The kernel (R9, spec/src/app lines, the source check), the parser (spec fn, ghost contracts,
  refused calls in bodies) and the generator (records, atoms, R9 candidates, declarations) are in place and their tests pass.
  The gate `ok_fib_iter` is NOT met. Its test program is kept outside the harness (it has no `.out`): it is blocked on the
  fib bound (D-M28 text). Decision needed from the user: prove a bound lemma for fib first (in packages/math, D-M30), or
  accept the test as a spec-only example with a bounded domain (n <= 2, which needs fib(2) and fib(3) from R9 recurrences).
- D-M29 (sum_to): BLOCKED on a new rule (monomial substitution, D-M29 text). Decision needed from the user: option (a),
  a rule R10 for substitution under a monomial, or drop the exit obligation and state the loop invariant without the closed form.
- D-M30 (M1 lemmas in packages/math): NOT STARTED, blocked by D-M28 (ok case) and D-M29.
- Known conflict (D-M16 amended, not resolved): a failed contract exits with 63, which a program's own `sys_exit(63)` shares.
  The ISA is frozen; a decision for the user.
- Biz repo (`/home/nhanjs/projects/biz`): no change in run 5 (B1 on rux-proof-b1, B2 on rux-proof-b2 from run 4, unchanged).

## 14. Status after run 6 (brief run6: D-M32 to D-M34, D-M30)

Gates after the run-6 changes (real numbers, full run of `gates6.sh` after the last generator change): check_proof 73/0
(run 5: 66), check_rux 240/0, check_vfy corpus 217/0 diff, mutants 684/0, rux mutants 4/0, check_x64 291 same, fixpoint ok
(318470 bytes), check_cli 115 same, check_summary 1069 same, check_bench 83 same, tier0 30/0, tier0_f64 20/0, bootstrap
stage 2 == stage 3. The check_summary stderr lines (missing `stdlib/*.rul`, `packages/tls`, `packages/ws_frame`) are the
same class as in run 5 and do not change the counts.

- D-M32 (R2 with a substitution inside products): kernel DONE (commit 55ab655); the generator does not write R2 yet; the
  `ok_sum_to` program is NOT proved through the generator (two gaps, see D-M32). The kernel proves the loop exit of
  sum_to by hand-written IR (`accept/sum_exit`).
- D-M34 (R9 facts by relation): DONE in the generator (ob_select_x, the 16-row R9 certificate). Gate `ok_r9_window` proved,
  mutant (relation filter off) not. Fixed on the way: placeholders in the argument of a spec atom at a call site of a
  requires (the file was refused by the kernel with `bad term in linear form`). Now opaque, sound, no fact.
- D-M33 (fib bounds): BLOCKED (a decision for the user, see D-M33: R3 needs a pair induction). `ok_fib_iter` NOT met.
- D-M30 (M1 lemmas in packages/math): NOT STARTED. `packages/` holds http, sqlite, tls, ws_frame and no math package; the
  layout is a decision. The fib lemmas are blocked by D-M33. The sum closed form has its exit step in the kernel (D-M32); its
  loop certificate (entry, preservation) is not written by hand (the generator would write it, and it needs D-M32's
  producer and the bounds of D-M32 (1)).
- Known conflict (D-M16 amended, not resolved): a failed contract exits with 63, which a program's own `sys_exit(63)`
  shares. The ISA is frozen; a decision for the user.
- Open, found in run 6: a spec call with a parameter in a requires is opaque at its call site (D-M34 fix). The fix that
  keeps the fact is to substitute the argument of the atom at the call site (the atom is re-made with the actual argument).

## 15. Status after run 7 (brief run7: D-M35 to D-M38)

Gates after the run-7 changes (real numbers, one full run of the gate list after the last change): check_proof 84/0 (run 6:
73), check_rux 240/0, check_vfy corpus 217/0 diff, mutants 684/0, rux mutants 4/0, check_x64 291 same, fixpoint ok (318470
bytes), check_cli 115 same, check_summary 1069 same, check_bench 83 same, tier0 30/0, tier0_f64 20/0, bootstrap stage 2 ==
stage 3. The check_summary stderr lines (missing `stdlib/*.rul`, `packages/tls`, `packages/ws_frame`) are the same as in runs
5 and 6. The 10 new proof tests are the 2 lemma certificates, 7 refusal mutants of them, and `ok_coef5` / `bad_coef17`.

- D-M35 (pair induction, R3 pair form, R9 base with several atoms): kernel DONE; generator producer OPEN. Gate `ok_fib_iter`
  NOT MET (see D-M35: the upper bound of fib at a variable index, and no producer). The lemma gates are met: fib_nonneg and
  fib_mono accepted, seven refusal mutants refused, including the brief's "drops the second hypothesis" mutant.
- D-M36 (packages/math layout): DONE (red test first, commit 3480205). Lemmas: fib_nonneg, fib_mono.
- D-M37 (coefficient search): DONE for at most 4 rows with {0, ..., 16}. The brief's "covers sum_to" is wrong: sum_to
  is still refused (`pending/ok_sum_to.rux`, 7 obligations). The search for more rows and larger coefficients is an LP
  search, OPEN.
- D-M38 (exit code 63 for a failed contract): KEPT, the conflict with a program's `sys_exit(63)` recorded. The user decides.
- D-M30 (M1 lemmas): partly. fib_nonneg and fib_mono are in packages/math. The sum closed form is still open (it needs the
  loop certificate, which needs the producer of R2 (D-M32, gap 2) and the coefficients of D-M37).
- Biz repo (`/home/nhanjs/projects/biz`): not touched in run 7 (the brief does not list it).

Open after run 7, and why:
1. The generator has no producer for R3 pair and for the R9 congruence at the loop entry (`a == fib(i)` with i = 0). Without it
   no obligation of a program uses the pair rule; the lemma files are hand-written.
2. The upper bound of fib at a variable index (D-M35): a decision for the user (options in D-M35).
3. sum_to (D-M32, D-M37): the coefficients 20 to 2000 for n <= 1000 need an LP search; for n <= 10 the coefficients are small,
   and the producer of R2 (D-M32, gap 2) is still missing.
4. The exit code of a failed contract (D-M38): the ISA is frozen; a decision for the user.
5. `rux/rux.rux` is 15,761 lines (over the 5000-line rule of D-M11; the exception is kept, not split in this run).

## 16. Status after run 8 (brief run8: D-M39 to D-M45, D-P11)

Done: D-P11 `Fin N` (D-M39), commits 2d7ea2b (red tests) and 298350a (implementation, tests, self-checks M5 and M6). Not
done, with the reasons in the D-M entries: item 2 (D-M41, no producer, no consumer), item 3 (D-M42, fib(90) > 2^24), item 4
(D-M40 and D-M43, R2 producer built and sound, gate blocked by the R1 window and by the linear kernel goal). Items 5 and 6 are
kept as they were (D-M44, D-M45). Decisions for the user: the new instantiation rule or invariant design for D-M41; a
monomial equality rule for D-M40 (b); the exit code for D-M44.

Gates: the real numbers of the final run are in the report of this run (not repeated here).

## 17. Status after run 9 (unified plan, doc/design/rux-kernel-general.md; D-P14 to D-P18)

G6 audit (run 9, before any new rule; brief order step 1). Kernel `rux/proof/oblig.rux` at 6993a42: 2850 lines, against
the 600-line target of section 3.3. Not met, and not reachable without a split of the kernel (a separate decision). Rule
text: R1 to R5, R9 (base, congruence, recurrence), the pair form of R3, and the instance rule of D-P14. Mutants per rule
(rux/tests/proof/mutants, 33 at 6993a42): R1 has no own file, its refusals are `flip_goal`, `drop_hyp`, `negative_cert`,
`noncanonical`; R2 6 (`r2_*`, `sum_exit_*`); R3 and its pair 8 plus 7 `fib_pair_*`/`fib_mono_*`; R4 2 (`cyclic_r4`,
`drop_side_r4`); R5 4; R9 5 (`spec_*`). Gate: no rule without a mutant holds. Result: check_proof 92/0 at 6993a42.

D-P17 (TCB budget, the brief's rule; set in run 9). The kernel is charged per rule. Budget: a new rule may add at most 300
lines of Rux to `oblig.rux` and needs an accepting test, a refusal with its exact text, and at least two mutants. The total is
capped at 3400 lines until a split is decided (D-P17 does not split the kernel). Why 300: the instance rule of D-P14 measured
281 lines, the same order as R2 with its helpers. A rule over the budget is refused in review, not silently accepted.

D-P14 (instance of a universal fact, kernel rule R11, kind 13; decided in run 9 by the brief, the blocker of D-M41 (b)).
Syntax: `rule R11 VAR BODY W`. BODY is an earlier accepted obligation of rule R3 (single or pair form, D-M19, D-M35) whose
universal variable is VAR: its claim is that for every VAR >= 0 its hyps imply its goal G(VAR). Accepted when (1) VAR is the
variable of BODY, (2) the hyp `1*W >= 0` is a hyp of this obligation (the domain of VAR), (3) every hyp of BODY is a hyp of this
obligation, (4) goal(this) equals goal(BODY) with VAR renamed to W (`renamef`: an app of VAR in its argument is replaced by the
declared app of the same spec fn at the renamed argument, otherwise refused). Why a rename, not a substitution by a form: the
gate needs a variable index (`fib_mono` at `i`), and a rename keeps the check to one name; a substitution by `i + 1` needs
merging of terms, which is not written (refused, see Limits). Soundness: the claim at W is the claim at VAR with VAR := W, which
the rename computes; the apps are the same spec values at the renamed argument.
Found on the way, a soundness gap of R3 (pre-existing, fixed here as part of D-P14): the rules `r3` and `r3p` tested "VAR is in no
hyp" and read the coefficient of VAR by the name only. A term that depends on VAR through an app atom (`fib(k)` is the symbol
`fk` with argument `1*k`) or a monomial (`k*k` is a symbol with pair k, k) is not seen by that test. The accepted obligation
"hyp `fk >= 1`, goal `fk >= 1`, R3 over k" then gave the instance `fib(i) >= 1` from `fib(k) >= 1` through R11. Fix: `r3` refuses a
hyp or goal term that depends on VAR (`dep`); `r3p` refuses such a hyp (`dep`) and a monomial in the goal (`monovar`), since its
`subst` rewrites apps but not monomials. The fib pair of `packages/math` has no hyp in its universal obligation, so it is unchanged.
TCB: +281 lines (2850 to 3131), within D-P17's 300. Kernel mutants and tests: `accept/inst_fib_mono` (fib_mono at the variable
index i: proved 6), `mutants/inst_wrong_app` (goal `fib(i+2) - fib(i)`: refused), `inst_no_domain` (no hyp `i >= 0`: refused),
`inst_body_not_universal` (BODY is a R9 base: refused), `r3_app_var_goal` (the R3 fix: the false claim refused),
`r3_app_var_inst` (the R3 fix seen through R11). Gate for D-P14 as the brief states it: fib_mono used at a variable index is
accepted and a wrong instance is refused (both met at the kernel level). NOT MET: the generator producer for it (the invariant
of `fib_iter` is written by the generator; no producer is written, D-M41), so `ok_fib_iter` stays NOT MET.
Limits (open, each a decision if needed): a rename whose target `W` already occurs in the goal or in an app argument is
refused (a merge of terms is not written); a monomial with VAR in the goal is refused; the instance at `i + 1` is not
supported. The fact that an app with VAR in its argument is not rewritten by `r3` is closed by refusing it, not by rewriting it.

D-P18 (monomial equality, kernel rule R12, kind 14; brief item 4 of run 9, closes the rule part of D-M40 (b) and D-M29 (a)).
Syntax: `rule R12 I J K BODY`, the arguments of R2. Same hyps X >= 0 and -X >= 0, same BODY condition and same hyp images as R2
(D-M32). The difference: the goal of this obligation is renamed under A := B (X = A - B, the substitution of D-M32: a name A is
renamed to B, a monomial with A in its pair is renamed to its declared B-monomial) and the renamed goal is compared with
goal(BODY) + K * X. Why: R2 renames only the hyps, so `i*i >= n*n` from `i == n` (the exit of sum_to with `return i*i`) cannot be
written: the monomial of i is a different atom. Soundness: under the hyps X = 0, so A and B have the same value, and a declared
monomial pair gives the same product; the renamed goal has the value of the goal. The kernel code is `r2gen(o, img)`, with r2 =
img 0 and r12 = img 1: the R2 path is unchanged (its tests are the same). TCB: +70 lines (3131 to 3201; cumulative 3201 against
the cap of 3400, D-P17). Tests: `accept/mono_eq` (proved 2: the goal `i*i >= n*n` from `i == n`, with `goal 0` by R1), mutants
`mono_eq_as_r2` (the same file with R2: refused, the monomial is not cancelled), `mono_eq_wrong_k` (K = 1: refused),
`mono_eq_same_hyp` (I and J the same hyp: refused, no negated pair), `mono_eq_undeclared` (no declaration of n*n: refused).
Gate status: the kernel part is met. NOT MET: `ok_sum_to` (n <= 10) through the generator. The producer of R2 and R12 is not
written (D-M40), and the R1 window of the generator is still 12 rows; so `pending/ok_sum_to.rux` is not proved by the pipeline.
D-P15 (division and modulo by a constant, decided in run 9; the brief's rule "simplest option that keeps the TCB small").
No new kernel rule (TCB +0). A division x / d and a remainder x % d with d a constant are linear in the atoms q and r:
x = d*q + r (two inequalities), 0 <= r and r <= d - 1, all with constant coefficients. R1 decides every fact of this form, so a
rule R10 would check nothing that R1 does not. What is trusted is the definition itself, that q and r are the quotient and
remainder of the program's `/` and `%`; that is a producer's claim, recorded with the tag `ssa` like every other definition of
the generator (D-M5), not a kernel rule. Gate (kernel level): `accept/divmod_256` (the sum of an encode/decode identity with
d = 256, proved), `mutants/divmod_wrong_const` (the identity with 255 in place of 256, the same certificate: refused). The generator side (`/ 256`
and `% 256` in a .rux program) is NOT done: it needs the producer of D-M5 for these operators.
D-P16 (the bridge from integers to i64, G10): DEFERRED, not started. Why: the IR bounds every integer by 2^24 (D-M2), and 2^63
needs big-number arithmetic in the kernel and an IR format change, which breaks the overflow argument of the kernel header.
The business gates do not need it: B amounts are bounded by a requires, 0 <= amt <= 2^24 (business spec 8.4). A later step, with
its own decision and TCB charge, when a requirement needs an amount above 2^24.
G8 (well-founded recursion on a natural measure): NO new kernel rule. Induction on a natural measure is R3 with VAR the measure
(its claim is for every VAR >= 0, D-M19); the decrease of the measure is an ordinary R1 obligation of the step. A measure that is
not a natural number is outside the plan (its well-foundedness is not in the kernel). Test: NOT written in run 9. Open.

Status of the unified plan after run 9 (doc/design/rux-kernel-general.md, brief-unified). Commits: 6993a42 (plan, start),
d1d3597 (D-P14, R11, R3 fix), 99ff39e (D-P18, R12, D-P15 test). Business repo `biz`, branch rux-proof-b3 (local): 2d00133 (B3),
16bccd1 (B5). Not pushed: the kernel phase gate is not met (below), so the brief does not allow a push.

- K: G6 audit DONE (2850 lines at start); D-P17 budget DONE (300 lines per rule, cap 3400; now 3201). D-P14 (R11) kernel DONE,
  generator producer NOT DONE. D-P18 (R12) kernel DONE, generator producer NOT DONE. R2 producer (D-M40): NOT DONE. fib_iter:
  NOT MET (no producer, and the upper bound of fib at a variable index is D-M35 (2)). sum_to with n <= 10 through the generator:
  NOT MET (the kernel step `i*i >= n*n` from `i == n` is proved by R12, the full loop is not). G1, G3, G4, G5, G12: not started
  in run 9 (not in the brief's ordered list).
- M: G8 DECIDED, no kernel rule (induction on a natural measure is R3; no lemma test written). G9 (D-P15) DECIDED, TCB +0, kernel
  gate met, generator side not done. G10 (D-P16) DEFERRED (2^63 needs a kernel format change; business does not need it, see
  D-B8/8.4). G11 (LP search, generator only): NOT STARTED (depends on the R2 producer). New lemma files in packages/math: NONE.
- B: B1, B2 unchanged. B3 DONE (2d00133). B5 DONE as a runtime contract (16bccd1; the induction over legs remains open).
  B4 BLOCKED: REQ-002 for n accounts needs a sum over a region at a variable index and its induction; no kernel decision for
  that yet (the instance rule of D-P14 covers a universal fact, not a sum over region cells). B6 BLOCKED by B4.

Gates at 99ff39e (the tree of the kernel was not changed after the gate run; real numbers): check_proof 105/0 (baseline 92/0),
check_rux 240/0, check_vfy corpus 217 same/0 diff, mutants 684 same, rux mutants 4 same, check_x64 291 same, fixpoint ok (318470
bytes), check_cli 115 same / 15 unsupported, check_summary 1069 same / 140 unsupported, check_bench 83 same / 11 unsupported,
tier0 30/0, tier0_f64 20/0, bootstrap stage 2 == stage 3. The check_summary stderr lines (missing stdlib/packages files) are the
same as in runs 5 to 8. biz (rux-proof-b3, 16bccd1): check.sh pass=7 fail=0 (B1, B2, B5); check_proof.sh (B2) pass=2 fail=0;
check_assumptions ok; tests/assumptions pass=2 fail=0. The biz scripts were run with the binaries of rux/build and the kernel
built from 99ff39e, because the staged binaries of the default paths lack `asm`.

## 18. Status after run 10 (brief-unified and brief-unified-2; D-P15 generator, D-P19, D-P20, math lemmas)

Commits on rux-memsafe-proof: 7128e55 pushed (origin 6993a42..7128e55, gates green at 99ff39e before it), 9497797 (D-P15
generator side and its tests), 4ef1e09 (divmod lemmas in packages/math, red first), 04e4917 (G3, the disjunction split).
Business repo (biz, local only): rux-proof-b3 at 16bccd1, no new commit in run 10 (B3 and B5 were run 9).

New decisions, each with its TCB effect (budget D-P17: 3201 lines of oblig.rux, cap 3400, unchanged this run):

- D-P15, generator side (run 10). `x / d` and `x % d` with an integer literal 1 <= d <= 2^24 (ob_divmod in rux.rux). The
  backend divides with idiv, which truncates toward zero, so the Euclidean facts hold for a dividend that is not negative
  only. Therefore the generator first writes the obligation `x >= 0` at the operator (kind 10, message "the dividend of a
  division or remainder by a constant may be negative"), then the ssa definitions `x = d*q + r`, `0 <= r`, `r <= d-1`, and,
  for `/`, `q >= 0`. The last fact is a consequence of the definition and of the obligation (256q = x - r >= -255 gives
  q >= 0 by integer rounding), added because R1 rounds each row alone (D-M3), and the certificate of `q >= 0` needs
  coefficient d on the negated goal (the generator's ob_cert searches {0,1,2} only). TCB +0 (no kernel rule).
  Tests: ok_divmod (encode with `%` and both bounds, decode with `/` and `0 <= result`; accepted from source, proved 9),
  bad_divmod_sign (requires -100 <= x <= 100 only: refused with kind 10), bad_divmod_const (`% 256` with ensures < 255:
  refused). Open: the upper bound of `/` (`result < 256` for x < 65536) needs coefficient 256 on the negated goal (G11).

- D-P20, G3: propositional split in the generator, no kernel rule (run 10). An ensures `A || B`, each disjunct a conjunction
  of at most two comparisons (ob_is_or, ob_ens_or in rux.rux), becomes two obligations: under b0 >= 0 (b0 the first row of B)
  every row of B holds; under -b0 - 1 >= 0 every row of A holds. Over the integers these two cases cover A || B, so the
  program's claim is their conjunction, and the kernel needs no split rule. The R5 rule of D-M19 is still in the kernel and
  still unused by the generator. TCB +0. Tests: ok_or_goal (`1 <= result || result <= x`, accepted, proved 4), bad_or_leaf
  (`2 <= result || result <= x - 1`, false at x = 0: refused in the second case). Limits, refused with K_OB_OR1: an equality
  disjunct (its split needs three cases), a nested `||`, more than two comparisons in a disjunct. Why not R5: R5 needs one
  claim for both cases, and `A || B` is not a linear row.

- D-P19, the region spec fn of B4 (`total(R, n)`, run 10 item 10): NOT implemented. Why: the defining equation
  total(R, k+1) = total(R, k) + R[k] reads a region cell at a variable index k, and the cell facts of D-M12 are for constant
  indices; the induction over n (R3) must then carry the cell read through R2 and R11. No IR form for a variable-index cell
  exists. Decision needed from the user: the IR form of a region cell at a variable index (with its bounds as R1 facts),
  and whether the induction over n is a pair induction (D-M35). B4 and B6 are blocked by this; nothing was written for them.

Items of run 10 not met, with the reason (the brief's decision, the blocker, the next step):

- Item 2, producers for R11 and R2/R12 (ok_fib_iter, ok_sum_to with n <= 10): NOT met. The generator emits R1 and R9 only
  (grep of rux.rux: no other `rule` emitter). Two blockers found in run 10 by reading the rules: (a) with `i#0 = 0` the monomial `i*i` cannot
  be renamed to 0: R2 renames names, not constants (D-M32), so the entry obligation of sum_to needs a zero symbol with a
  monomial declaration, or a monomial-to-constant step; this is a design choice, not a generator fix. (b) the R1 window of
  12 rows and the coefficient search of ob_cert (see G11). For ok_fib_iter also: no source form names the lemma fib_mono (the
  R11 instance needs the lemma's certificate in the same file), and the upper bound of fib (D-M35 (2)) is open.
- Item 3, G11 (LP over rationals, generator only): NOT started. Why not a small change: the rule line of ob_emit prints
  coefficients by ob_digit in base 2 or 3 (G_OBCBS), so an LP solution needs a storage slot for arbitrary coefficients and a
  new print path. The OB_TMP scratch area has 256 slots (OB_CELL starts at OB_TMP + 256), and ob_cert uses 160..174 of it; the selection
  of ob_select writes 240 + c for each selected fact, so it can pass 255 and overlap OB_CELL (not checked in run 10). Next step: a separate slot region in r_ob, then the simplex, then the rule print. The kernel
  does not change (it accepts any coefficient, see accept/divmod_256 with 256). Gate sum_to n <= 1000 also needs item 2.
- Item 4, G1 (named rulesets): NOT started. The generator has no source form for a lemma name; decision needed.
- Item 5, G4 and G12 (existential with a witness): NOT started. The source has no `exists`, the IR has no exists, and R11
  takes a variable name as its instance (D-P14), not a term. A term witness needs an IR form: decision needed.
- Item 6, G5 (Vec<T, n>): not implemented, as decided (waits for a business need; B4 is blocked, so the need is not met).
- Item 8, G10 (bridge to i64): deferred (D-P16), as decided. Business amounts stay within 2^24 by their requires (A-001).
- Item 9, math lemmas: packages/math has fib_nonneg, fib_mono (run 7) and divmod_256, divmod_256_upper (run 10, red first,
  one mutant divmod_upper_coef255, refused). The sum closed form for n <= 1000 needs G11: not written.
- Item 11, B6: blocked by B4.

Gates at 04e4917 (one battery run of this session, real numbers; the tree was not changed after it):
check_proof 113/0 (baseline 105/0 at 7128e55, run 9), check_rux 240/0, check_vfy corpus 217 same / 0 diff, mutants 684 same,
rux mutants 4 same, check_x64 291 same, fixpoint ok (318470 bytes), check_cli 115 same / 15 unsupported, check_summary 1069
same / 140 unsupported (the stderr lines about the missing packages/tls, stdlib/vec and packages/ws_frame files are the same
as in runs 5 to 9), check_bench 83 same / 11 unsupported, tier0 30/0, tier0_f64 20/0, bootstrap: stage 2 == stage 3 (asm
391009, vfy 506997, x64 318470 bytes). biz (rux-proof-b3, 16bccd1, with rux/build rux and rulc and the kernel built from
04e4917): check.sh pass=7 fail=0, check_proof.sh (B2) pass=2 fail=0, check_assumptions ok (3 requirements, 7 certificates).

Pre-existing, not changed in run 10: rux/check_proof.sh is mode 644 in git (run it with `sh`), and rux/rux.rux is
16013 lines (15893 at 7128e55), over the 5000-line target of the brief; splitting it is a separate task. The file header
still names rux/rux/gen.py as the generator; it is stale (rux.rux is the source).

## 19. Status after run 11 (brief-unified-3: G11 simplex, C, partial A and B; D, E, F, G not started)

Repo: rux-memsafe-proof. Kernel `rux/proof/oblig.rux` unchanged (3201 lines, TCB unchanged, cap 3400). Business repo
(biz, local only): rux-proof-b3 at 16bccd1, no new commit in run 11 (B4 and B6 need D, which is not started).

New decisions, each with its TCB effect (all generator-only, TCB +0):

- D-P21, G11 (rational simplex, generator only; the lead's item A). `rx::ob_lp` in rux/rux.rux runs when no mask of
  ob_cert works (coefficients in {0,1}, {0,1,2}, {0..16} and base 3), and at once for more than 14 rows. Phase 1 of the
  simplex (Bland's rule) on an integer tableau (OB_LP: 67 rows of 96 columns, rhs in column 95) solves
  A lambda = 0 and -sum c_j lambda_j - t = 1 with lambda, t >= 0. A pivot multiplies the other rows by the pivot element
  (positive) and divides each row by the gcd of its entries. The basic solution is rational: each basic value rhs/pivot is
  reduced, and the lcm of the denominators scales it to integers. The integers are checked by ob_coef_ok (the kernel's
  contradiction test: no symbol, constant < 0, |d| <= 2^24) before they are printed from OB_COEF (G_OBLP = 1). The kernel
  checks the printed rule as before, so a fault here can only make the search fail. Limits (the search gives up, nothing is
  emitted): 64 symbols, a tableau entry above 2^30 (the pivot guard), a denominator above 2^40, a coefficient above 2^24,
  1000 pivots. Why: the bounds of coefficient 256 (ok_divmod_upper, D-P15 open item) and 17 (ok_coef17) need coefficients
  beyond the sets of ob_cert.
- D-P21, window (generator only). ob_select_x keeps all facts when at most 13 are in scope (unchanged). Above 13 it selects
  up to 24 facts that share a symbol with the goal (was 13). The positions of the selection are in OB_SEL (32 slots); they were
  in OB_TMP+240, which would have overlapped OB_CELL at 24. Why: sum_to needs the requires of n among the facts of its
  preservation obligations, and the 13-fact window dropped them (obligation 20 of ok_sum_to).
- C (zero constant in a monomial): MET without new code. `let i = 0` sets the definition of its symbol to the constant 0
  (S_LET, OB_DEF), so ob_expand gives i*i = 0. Test ok_zero_mono (proved 10). Decision recorded: a monomial with a literal 0
  factor is the zero polynomial by this expansion; TCB +0.
- Loop step (part of B, a finding): the preservation of `2*s == i*(i+1)` needs mono(i5,i5) = mono(i3,i3) + 2 i3 + 1 from
  i5 = i3 + 1. The assignment definition already gives it (obligations 17 and 18 of ok_sum_to show mono5 + 2 i3 + 1). R2 and
  R12 cannot do this step: their X = A - B has no constant, and i5 = i3 + 1 has one. They are needed for the loop exit
  (`i == n` gives i*i = n*n, R12), which is not written yet.

Test changes (not golden files; the reason is recorded):
- bad_coef17 claimed y >= 0 from 0 <= x and 17 x <= y. The claim is true (x >= 0 gives 17 x >= 0). Its refusal (D-M37) was the
  search limit of 16 that D-P21 removes. Split: ok_coef17 (accepted, proved 3) and a new bad_coef17 with a false claim
  (`result >= 1` at x = 0, y = 0), refused by the kernel; its .err is the kernel's output.
- New: ok_divmod_upper (x / 256 < 256 for x < 65536, proved 5) and bad_divmod_upper (x < 65537, refused), both through the
  simplex; ok_zero_mono (C).

Items not met, with the reason and the next step:

- A, the gate sum_to with n <= 1000: NOT met. Obligations 19, 21, 22 and 23 of ok_sum_to get no certificate. Two causes, read
  from the trace of the simplex: (a) a tableau entry passes 2^30 (the pivot guard fires in 2 of the 5 calls), because the rows
  carry constants near 2^20 and 2^24 and the entries grow with each pivot; (b) in 3 calls the phase 1 ends with an objective
  value above 0 (no certificate in the window). Next step: multi-word integers in the tableau (or a split of the constant
  column), then the window of 24 facts is re-checked.
- B, the producers: NOT met. R11 (ok_fib_iter), R2 (exit) and R12 (monomial equality, `i*i >= n*n` from `i == n`, ok_sum_to's
  exit) are not written in this run. ok_sum_to with n <= 10 is refused (the same obligations as above; its constants 20 and 60
  are small; its obligations were not traced in run 11, so the cause is not known).
- D (D-P19, the region read at a variable index, B4): NOT started. The brief's decision (an opaque atom `bal$k`, total(R, n) by
  its equation as for fib) is not implemented; no test was written.
- E (witness term, G4 and G12) and F (named lemmas, G1): NOT started. Both need source syntax (`use NAME(args)`, a witness term)
  and parser work in rux.rux, not done in this run.
- G (B6) and the business B4: blocked by D.

Gates at the commit of this section (real numbers, one battery run after the last source change; bootstrap stage 2 == stage 3,
asm 391009, vfy 506997, x64 318470 bytes): check_proof 117/0 (baseline 113 at 04e4917; +1 for each of ok_coef17 split, the
divmod upper pair and ok_zero_mono), check_rux 240/0, check_vfy corpus 217 same / 0 diff, mutants 684 same, rux mutants 4
same, check_x64 291 same, fixpoint ok (318470 bytes), check_cli 115 same / 15 unsupported, check_summary 1069 same / 140
unsupported (the stderr lines about the missing stdlib/vec and packages/ws_frame files are the same as in runs 5 to 10),
check_bench 83 same / 11 unsupported, tier0 30/0, tier0_f64 20/0. biz (rux-proof-b3, 16bccd1, with the binaries of
rux/build): check.sh pass=7 fail=0, check_proof.sh (B2) pass=2 fail=0, check_assumptions ok (3 requirements, 7
certificates). tests/assumptions not rerun in this run.

## 20. Status after run 12 (brief-unified-4: items 1 to 9; commit 071c78e on rux-memsafe-proof)

Kernel `rux/proof/oblig.rux` unchanged (3201 lines, TCB +0 in this run, cap 3400). The generator is `rux/rux.rux`
(16668 lines; the brief's 5000-line rule for .rux files is not met, and was not met before this run: 16373 lines at cc5e4a5, not split here).

New decisions (generator only, TCB +0 each):

- D-P22, rule R12 producer (brief item 2; closes the generator part of D-P18 for the loop exit). `rx::ob_r12_find` in
  rux/rux.rux: when neither R1 nor R9 gives a certificate for a goal G, look for two selected hyps I (X >= 0) and J
  (-X >= 0), X = 1*A - 1*B, no constant. G' = G with A := B (`rx::ob_rename`: a name is renamed, a monomial takes the
  declared monomial of its new pair, looked up without creating a symbol; an app atom in G refuses). When R1 proves G' from
  the same hyps, the obligation is written as `rule R12 I J 0 BODY`, after its BODY (the obligation of G', written just before).
  Why: sum_to's exit (`i == n` gives `2*s == n*(n+1)`) needs i*i = n*n; the kernel rule existed (D-P18) and had no producer.
  How to apply: the body must select the same facts as the obligation (G_OBSELM = 1 selects by relation to the goal, so
  ob_r12_find compares the two selections and restores the saved one, `rx::ob_sel_save/ob_sel_same/ob_sel_restore`); the
  monomials of G and G' are declared by `mono` lines (`rx::mono_decls`, after `app`), only when R12 is written, so no existing
  .oblig changes. The flags of ob_cert (G_OBLP, G_OBCBS) are saved and restored when R12 is not written.
  Test: ok_sum_to.rux (n <= 10, proved 28, its .out), bad_sum_to.rux (a false ensures, refused, its .err). Mutant selfcheck in
  check_proof.sh (`r12-rename`): a generator with g2 = goal must not prove ok_sum_to.
- D-P22, test change in ok_sum_to.rux (the item 1 root cause). Obligation 22 (preservation of `s <= 55`) is not implied by the
  invariant's facts: the model i = 9, i*i = 101, s = 55 satisfies every hyp (i*i <= 20*i, i <= n <= 10, 2*s = i*i + i) and gives
  s = 65 after the step. The kernel's refusal was right. The bound is 104: from i*i <= 20*i and i <= 9 the facts give 2*s <= 209.
  The postcondition (2 * result == n * (n + 1)) is unchanged. Why: the lead asked not to weaken the test; the invariant constant
  was not provable, so it was corrected, not the claim. Recorded here so the change is visible.
- D-P23, simplex entry guard (brief item 4, partial). `rx::ob_lp_pivot` refuses an entry above 2^31 - 1 (was 2^30). Why:
  with |entry| <= 2^31 - 1 a product p * x is below 2^62 and p*x - a*y below 2^63, so the next pivot does not overflow. The
  guard only makes the search give up; ob_coef_ok and the kernel still check every certificate.

Items of brief-unified-4 (DONE, PARTIAL or OPEN, with the reason):

1. DONE. Root cause of ok_sum_to (n <= 10) failing: obligation 22 (above: not implied, a counter-model) and obligations 23 and 24
   (the exit, no R12; D-P22). Gate met: ok_sum_to accepted from source (proved 28), bad_sum_to refused.
2. DONE for the exit step. R12 producer (D-P22). Gate met: the exit obligations are produced and checked from source; the
   mutant `r12-rename` (no renaming) is refused. The R2 producer (`rule R2`, substitution of a term, D-M40) is not written:
   ob_r12_find covers the cases of the gate, and the substitution by R2 is not needed for sum_to.
3. OPEN: ok_fib_iter (R11 at a variable index). Reasons, in order: (a) the generator has no R3 emitter at all (grep of
   rux/rux.rux: no `rule R3`, no `rule R11`); R11 needs a BODY that is a rule R3 certificate (D-P14); the pair induction of
   fib_mono exists only as a hand-written certificate (packages/math/fib_mono.oblig, D-M41); (b) the source form that names the
   lemma (`use fib_mono(i)`) does not exist (item 6, F). (c) the upper bound of fib that ok_fib_iter needs is not proved (D-M33).
   Next step: F (item 6) first, then the R3 pair producer, then R11; the R11 test is ok_fib_iter (accepted) and a wrong instance (refused).
4. PARTIAL: sum_to with n <= 1000 (the pending program, pending/ok_sum_to.rux, not in the harness). With guard 2^31 - 1,
   obligation 20 (preservation of `i*i <= 2000*i`) gets a certificate; obligation 22 (`s <= 1000500`) still gets none. Diagnostic,
   not committed: with the guard at 2^40 the kernel accepts the whole program (its certificate exists), but a product of two
   entries then overflows i64. The next step (not done): a two-word tableau entry (a product and a gcd of two-word values), or
   a split of the constant column as the lead allowed; either is a multi-word arithmetic change in ob_lp. The wrong-constant
   refusal for n <= 1000 is not written (it is refused by the same kernel path as bad_sum_to).
   The lead's "split the constant column" option was not tried in run 12 (not measured). The measured fact is only that
   obligation 22 needs entries above 2^31 in the tableau.
5. OPEN (design gap, not started). D-P19: the region read R[k] at a variable index and total(R, n), with its equation as for
   fib (D-M28). The D-M28 pattern unfolds a spec fn only at constant arguments (R9: args 0 or 1). total(R, k+1) = total(R, k) +
   R[k] at a variable k is an instance of a universal equation; the equation has no proof in the kernel (it is a definition),
   and the instance rule R11 needs a BODY (an R3 certificate of the equation), which is itself the definition. So D-P19 needs
   a new kernel rule for definitional equations (instances of a spec fn's equation at a variable index), not the plain R11 of
   the brief. This is a decision for the lead (TCB: a rule of at most 300 lines under D-P17, not written). Needed before it
   also: an R3 emitter (item 3). No test was written.
6. OPEN. E (witness term) and F (`lemma NAME ...` and `use NAME(args)`): the source syntax and the parser of rux.rux are not
   written (no `exists`, no `lemma`, no `use` in the grammar). F is the prerequisite of item 3. Nothing written, no test.
7. OPEN (blocked by 5). B4 (n accounts, REQ-002 over all accounts): needs D-P19. Not started in biz.
8. OPEN (blocked by 7). B6 (multi-currency, one total per currency): needs B4. Not started.
9. DONE for the budget. proof/oblig.rux: 3201 lines (unchanged; cap 3400, D-P17; the 600-line target of rux-proof.md:78 is
   still far above). This run added no kernel rule, so no rule was charged to the budget. D-P22 and D-P23 are generator-only.

Review of run 11's test change (bad_coef17, required by brief-unified-4). Run 11 changed the test that claimed a true statement
(`0 <= x && 17 x <= y` gives `y >= 0`) and was refused by the search limit of 16 (D-M37). That old test checked a limit of the
generator, not a soundness property. Measured in run 12 with the pre-simplex generator (rux.rux of 097ce04, built again by the
current toolchain) and the current one:
- old generator, old bad_coef17 (true claim): refused (the old .err, green). Current generator, old bad_coef17: accepted
  ("proved 3"), so the old test would have turned red after the simplex. The change was forced by D-P21.
- old generator, new ok_coef17 (the true claim): refused, red. Current generator: accepted, green.
- old generator, new bad_coef17 (false claim `result >= 1` at x = 0, y = 0): refused, green. Current generator: refused, green.
So the split did not turn any gate green by itself: with the old generator it adds one red test (ok_coef17) and one green test;
the gate count rose by the new tests only (check_proof 113 to 117 in run 11, of which 4 are new tests). No golden file changed.

Gates at commit 071c78e (real numbers, one battery run after the last source change; bootstrap stage 2 == stage 3, asm 391009,
vfy 506997, x64 318470 bytes): check_proof 120/0 (baseline 117/0 at cc5e4a5), check_rux 240/0, check_vfy corpus 217 same / 0
diff, mutants 684 same / 0 diff, rux mutants 4 same, check_x64 291 same, fixpoint ok (318470 bytes), check_cli 115 same / 15
unsupported, check_summary 1069 same / 140 unsupported, check_bench 83 same / 11 unsupported, tier0 30/0, tier0_f64 20/0.
biz (rux-proof-b3, 16bccd1, no new commit; gate run with the current rux/build binaries, the scripts' default paths point
at another job's directory): check.sh pass=7 fail=0, check_proof.sh (B2) pass=2 fail=0, check_assumptions ok.

## 21. Status after run 13 (brief-unified-5: items 1 to 9; rule R13, the lemma F; commit on rux-memsafe-proof)

Kernel `rux/proof/oblig.rux`: 3285 lines (was 3201; +84 for rule R13, D-P25; cap 3400, D-P17, 115 lines left).

Item 1 (review of the invariant 55 to 104 in ok_sum_to, D-P22). DONE, the change is kept.
- The postcondition `2 * result == n * (n + 1)` follows from the invariant conjunct `2 * s == i * (i + 1)` and the exit
  (`!(i < n)` with `i <= n` gives `i == n`, so `2 * s == n * (n + 1)`). It does not use the bound on s. So the bound can be
  anything that the loop keeps, and the postcondition holds whatever the bound.
- The bound `s <= 104` is true at every state: for n <= 10, s = i(i+1)/2 <= 55 always. It is not a weakening that makes the
  claim false; it is a looser true bound. It is inductive from the other conjuncts (kernel-checked, obligations of the loop),
  because `i*i <= 20*i` and `i <= 9` in the body give `2*s <= 189`, so `2*s' <= 209` and `s' <= 104`.
- Test added: `bad_sum_to_inv.rux` (the same loop without the equation `2*s == i*(i+1)`, the bounds only): refused by the kernel at
  the preservation of the invariant and at the ensures, its .err (green). This is the required mutant with a weaker invariant
  that does not imply the postcondition.

Item 2 (F, named lemma and `use`). DONE for the square lemma; the form differs from the brief in one point (D-P25).
- Source: `lemma NAME(x: i64) ensures x * x >= 0 {}` at item level (the only shape; the body must be empty; any other shape
  is refused at its declaration, `bad_lemma_shape.rerr`). `use NAME(e)` in the header of a function (between its requires,
  ensures and the body) is a fact for the ensures of that function. A `use` of a name that is not a declared lemma above the
  function is refused (`bad_use_unnamed.rerr`).
- Why R13, not R11 (D-P25): R11 takes a name for the instance (D-P14). `use sq_nonneg(a - b)` is a term, so it cannot be an R11
  instance without a fresh name and an equation (not available). R13 takes the linear form L and the kernel expands L * L.
- Generator: `rx::ob_r13_try` writes an ensures atom as `rule R13 K L` when goal - L*L is a constant K >= 0. The argument is
  evaluated with G_OBMATH = 1 (the integer meaning, as the contract facts): without it `ob_arith` returns an opaque symbol
  for `a - b` (found in run 13, the first version proved nothing). The monomials of L*L are declared by `ob_mdecl`.
- Not done: `use` in a `requires` (a call-site obligation of the instance is not written: the use is only read for ensures);
  a `use` as an atom of an `||` ensures (ob_ens_or is not changed); a lemma with a body; a non-square lemma.
- Gate met: `ok_amgm.rux` (a*a + b*b >= 2*a*b, `use sq_nonneg(a - b)`): proved 1. `ok_amgm_slack.rux` (with +1): proved 1.
  Refused: `bad_amgm_ineq.rux` (3ab, false), `bad_amgm_arg.rux` (use sq_nonneg(a + b): the claim is true, the instance does not
  prove it), `bad_use_unnamed.rux`, `bad_lemma_shape.rux`. Kernel IR tests: accept/sq_amgm (proved 1, round trip), ir/r13_basic
  (round trip), mutants r13_bad_arg, r13_bad_ineq, r13_neg_k, r13_slack_wrong, r13_nodecl. Self-check `r13`: a generator whose
  ob_r13_try never sets the flag must give ok_amgm an obligation the kernel refuses.

Item 3 (R11 producer for ok_fib_iter, from a named universal fact). OPEN. Reasons: (a) the generator has no R3 emitter, so the
pair induction of fib_mono exists only as the hand-written certificate packages/math/fib_mono.oblig (accepted in accept/
inst_fib_mono); (b) F supports only the square lemma; a named fib fact needs its body as an R3 certificate, which R11 requires
(BODY is kind 3 or R3-pair); (c) no test program ok_fib_iter exists in rux/tests/proof. Next: an R3 pair emitter for a
lemma with a body, then the R11 producer and the test.

Item 4 (D-P19, D-P24: the region read R[k] at a variable index, total(R, n)). OPEN, not decided here. The lead's plan (the defining
equation registered as a named universal lemma through F, the use at a variable index by R11) needs two things that do not exist:
(a) F for a lemma that is not the square fact; (b) a BODY of R11 that is an accepted R3 certificate of the equation. The equation
total(R,k+1) = total(R,k) + R[k] has the cell atom R[k]; the spec record of R9 (C1, C2, C0 over apps) cannot state it. So either the
equation is a trusted axiom (TCB, not counted as +0: the kernel would accept a fact it does not check) or R9 needs the cell term
(a new record form). This is a decision for the lead; no D-P24 is recorded and no code was written for it.

Item 5 (E, existential witness). OPEN, design recorded. The witness must be a value at run time as well as in the proof: an
ensures is also checked at each return by the program (rux.rux, D-M16, the ensures before the return), so a name `k` of the
witness would need a run-time local, and the front end refuses an unknown name in an ensures (ck_clause). A proof-only witness
(substitution of TERM for k, through the binder G_OBBT/G_OBBR of ob_name) is sound but leaves the program's own check
unresolved. No exists in the IR, and no R11 with a term: the instance of a witness is a direct substitution. Decision for the lead:
bind the witness as a run-time local at the return (codegen change) or keep it proof-only.

Item 6 (B4, REQ-002 for n accounts). OPEN, blocked by item 4 (no total spec fn, no D-P24). biz unchanged: REQ-002 stays
runtime-checked for 3 accounts (src/ok_ledger.rux, src/bad_conservation.rux).

Item 7 (B6, two currencies). OPEN, blocked by item 6.

Item 8 (sum_to with n <= 1000, two-word tableau entries; run 12 item 4). PARTIAL, not done in this run (the lead's decision).
Reason: run 12's measurement, obligation 22 needs tableau entries above 2^31, and the two-word entry is a multi-word arithmetic
change in ob_lp (not started). The split of the constant column was not tried.

Item 9 (budget). DONE. oblig.rux 3285 lines, cap 3400 (D-P17). The only new kernel rule is R13: 84 lines, within the 300 of D-P17.

D-P25 (rule R13, item 2; brief item 2 of run 13). TCB: +84 lines of kernel; the rule is a check of goal - L*L - K == 0 with
K >= 0. Trust added: none new in kind, but R13 uses the meaning of the `mono` lines (NAME = A * B) which R12 already trusts (D-M21,
D-M32). The kernel does not check that a `mono` line is the product of its pair: a generator bug there would be unsound for R12
and R13 alike. Decision for the lead: keep it as the generator's trust (as D-M21 says), or check the products in the kernel.
Budget: 84 of 300 lines.

Gates at this commit (real numbers): check_proof 135/0 (run 12: 120/0; +1 invariant test, +6 F tests, +1 accept, +1 ir, +5 mutants,
+1 self-check), check_rux 240/0, check_vfy corpus 217 same / 0 diff, mutants 684 same / 0 diff, rux mutants 4 same, check_x64 291
same, fixpoint ok (318470 bytes), check_cli 115 same / 15 unsupported, check_summary 1069 same / 140 unsupported, check_bench 83
same / 11 unsupported, tier0 30/0, tier0_f64 20/0, bootstrap stage 2 == stage 3 (asm 391009, vfy 506997, x64 318470 bytes).

## 22. Status after run 14 (brief-unified-6: decisions 1 to 8; no kernel or generator change; start commit f7569b9)

Result in one line: no kernel line and no generator line changed in this run. Three decisions were checked against the code
and found to need a design step first (mono check, fib lemma form, D-P24). Two were deferred by the brief. The budget is
unchanged. The gates are the same as at f7569b9 (measured again at the start of this run, see the end of this section).

Decision 1 (the R13 trust, `mono` lines). NOT MET as written; the trust D-M21 / D-M32 is kept (D-P26).
- The check asked for is that `mono NAME A B` agrees with NAME's SSA definition in the IR. The IR has no such definition.
  A monomial appears only as an atom in hyps and goals (accept/mono_eq, accept/sq_amgm, accept/sum_exit): the `mono` line is
  its only meaning, and the kernel reads the pair only in R2's substitution (sig) and in R12/R13 (mono_find). A product of two
  program variables is never written as an equation over the pair. So a check of the pair against an IR definition would compare
  the line with itself. The check needs a product form in the IR (for example `prod y A B`); that form would then be trusted in
  the same way, so the trust moves, it does not go away.
- Where the risk lies: the generator maps a program product to a pair (ob_mono, keyed by the pair, rux.rux 13567) and writes
  the declared pair (mono_decls, rux.rux 16042). A wrong pair in either would make an R12/R13 proof sound only for the wrong
  product. Recorded as the risk; nothing in the kernel can see it.
- Not done: a kernel line for it (estimated 0 lines of real check). TCB +0.

Decision 2 (fib: `use fib_mono(i)`, `use fib_nonneg(i)`, ok_fib_iter). OPEN, with two decisions recorded (D-P27, D-P28).
- Bound: the brief's fib(90) cannot be a bound of the proof. fib(90) = 2880067194370816120 > 2^31 (the simplex guard) and
  > 2^24 (the limit of every constant, ob_fits, D-M6). The sum a + b of the loop is fib(i+2). The largest i with
  fib(i+2) <= 2^24 is i = 34 (fib(36) = 14930352 <= 16777216 < fib(37) = 24157817). This is D-P27: the program's requires
  is `0 <= i` and `i <= 34`. TCB +0. (D-M42 said 33; 34 is the exact bound.)
- Form and producer: the generator has no producer for rule R3 (no `rule R3` is written by rux.rux) and none for rule R11
  (`rule R11` is not written by rux.rux either). Both kernel rules exist (D-M19, D-M35, D-P14). Missing: (a) a source form for a
  lemma with a proof; the source has only the empty-body lemma of F (D-P25); (b) the BODY of R11 must be an accepted obligation
  of the same file, and the fib pair certificate exists only as packages/math/fib_mono.oblig and fib_nonneg.oblig.
  D-P28 (recommended, not decided by code): the program's .oblig is the concatenation of the library .oblig and the program's
  obligations (the kernel checks the whole file), and the generator writes R11 with BODY = the library's obligation number plus
  the offset of the library (its count is a constant of the library file, checked by the kernel's header). A fixed text copy
  of the certificate inside rux.rux is refused: it would be a second copy of packages/math.
- Also still open for ok_fib_iter: the R9 congruence at loop entry (a == fib(i) at i = 0, D-M41 (a)) and the variable-index
  bound of the sum (D-M41 (b)). Not implemented in this run.

Decision 3 (D-P24: R9 extended to a region read R[k] in a spec fn body, the equation of total(R, n)). NOT IMPLEMENTED. Superseded
by D-P29, which the brief's gate cannot be met without.
- Why the decision as written is unsound: a spec app atom is keyed by (spec index, argument form) only (rux.rux spec_atom_idx,
  15935; the call of a spec fn, 14110: "its value, no effect on the cells"). A spec fn that reads a region has a value that
  depends on the state of the region. With the atom keyed by the argument alone, total(bal, n) before a store and after it would
  be the same atom, and an ensures that uses the difference would be proved from a false equation. So R9 can be extended for a
  cell term only with state versions (below).
- The gate (ok_ledger_n for n in 4..10, a conserving transfer accepted, a non-conserving one refused) needs the state, because
  the claim is total after the transfer == total before it. A fixed-region spec (no store in scope) would be sound with the
  R9 extension, but it is not REQ-002.
- D-P29 (the design that can meet the gate): (a) a version of each region, incremented at each store (the cell table of
  ob_cell_put already has the stores in order); (b) the app atom of a spec fn keyed by (spec index, argument form, region version);
  (c) the cell atom R[lin] keyed by (region, version, index form), with the index bounds as R1 facts (D-M8); (d) the frame claim
  total(R', n) - total(R, n) is an R3 induction over n, with a case split (R5) on whether the index of each store is below k.
  The kernel change is R9 with a cell term (kind 11 with a fourth argument) plus the case split, estimated at 100 to 150 lines,
  which does not fit the 115 lines left under the cap (D-P17) unless the cap is raised. This is a decision for the lead; it is
  the blocker of decisions 5 and 6.
- TCB: +0 in this run (nothing written).

Decision 4 (E, the existential witness). DEFERRED (the brief's decision). Reason: no REQ or example in the business layer or in
packages/ needs an existential. No parser change (D-P30).

Decision 5 (B4, REQ-002 for n accounts). OPEN, blocked by decision 3 (D-P29). The gate (check.sh, check_proof.sh,
check_assumptions.sh with a B4 case) is NOT MET: no B4 case was added, because the case cannot be proved yet. The REQ-002 row of
spec/evidence.md now names this blocker (the status is unchanged: runtime-checked for 3 accounts).

Decision 6 (B6, two currencies). OPEN, blocked by decision 5 and by decision 3. Not started.

Decision 7 (two-word tableau entries, the brief's "item 8"). DEFERRED (the brief's decision). Reason: needed only for
obligations with entries above 2^31; n <= 10 and the fib and REQ-002 examples do not need it. The LP guard stays at 2^31
(D-P23). No code (D-P31).

Decision 8 (budget). DONE, no change: oblig.rux is 3285 lines, cap 3400 (D-P17), 115 lines left. No rule was added in run 14.

New decisions of run 14 (TCB effect; none adds kernel code):
- D-P26 (decision 1): the mono pair is trusted (D-M21, D-M32); no kernel check. TCB +0.
- D-P27 (decision 2): fib bound i <= 34 (fib(i+2) <= 2^24), not fib(90). TCB +0.
- D-P28 (decision 2): a lemma with a proof is a library .oblig concatenated before the program's obligations; R11 BODY by
  number (recommended; not implemented). TCB +0 now.
- D-P29 (decision 3): D-P24 superseded; a region read in a spec body needs state versions (estimate 100 to 150 kernel lines,
  not charged). TCB +0 now.
- D-P30 (decision 4): E deferred. TCB +0.
- D-P31 (decision 7): two-word tableau deferred. TCB +0.

Gates (the same tree as f7569b9; the numbers below were measured at the start of run 14 and are repeated at the final commit):
check_proof 135/0; check_rux 240/0; check_vfy 217 same / 0 diff, mutants 684 same / 0 diff, rux mutants 4 same / 0 diff;
check_x64 291 same, fixpoint ok (318470 bytes); check_cli 115 same / 15 unsupported; check_summary 1069 same / 140 unsupported;
check_bench 83 same / 11 unsupported; tier0 30/0; tier0_f64 20/0; bootstrap stage 2 == stage 3 (asm 391009, vfy 506997,
x64 318470 bytes). Business (biz rux-proof-b3): check.sh pass=7 fail=0; check_proof.sh pass=2 fail=0; check_assumptions ok.

## 23. Status after run 15 (brief-unified-7: items 1 to 9; no kernel or generator rule added; start commit aaf202d)

Result in one line: one test added (the guard of D-P35); the kernel is unchanged at 3285 lines, cap 3400. Items 1 to 6 are
NOT MET, and the reason is in the design, not in the budget: the fib lemma pipeline needs three things the IR and the
generator do not have (D-P34), and the state-aware spec atoms need a front-end extension that the brief did not count (D-P35).
The brief says to stop and report with the number when an item needs more; this run does that for item 4 and the items after it.

Gates at the start of run 15 (the tree at aaf202d, measured first): bootstrap stage 2 == stage 3 (asm 391009, vfy 506997,
x64 318470 bytes); check_proof 135/0; check_rux 240/0; check_vfy 217 same / 0 diff, mutants 684 same / 0 diff, rux mutants
4 same / 0 diff; check_x64 291 same, fixpoint ok; check_cli 115 same / 15 unsupported; check_summary 1069 same / 140
unsupported; check_bench 83 same / 11 unsupported; tier0 30/0; tier0_f64 20/0. Business (biz rux-proof-b3): check.sh pass=7
fail=0; check_proof.sh pass=2 fail=0; check_assumptions ok. Note: rux/check_proof.sh is not executable in the checkout
(it is run as `sh rux/check_proof.sh`, as before).

Item 1 (D-P27, fib bound i <= 34). PARTIAL: the decision stands (D-P27, TCB +0); the gate is NOT MET. ok_fib_iter is not
accepted: the loop of iterative fib with `requires 0 <= n && n <= 34` is refused at its first obligation, the entry of the loop
(`a == fib(i)` and `b == fib(i + 1)` at i = 0 need fib(0) = 0 for the variable i: the congruence of D-M41 (a), not written).
The same program with n <= 90 is refused at the same obligation, so that run does not isolate the bound. No test was added
for the accepted case (it would be a known failure); no .err was written to hide the gap.

Item 2 (D-P28, a proved lemma as a .oblig file, `use NAME(args)` loads it). OPEN, not implemented. Three blockers, in order:
(a) The generator reads stdin only (rux NAME.rux --oblig < NAME.rux). A certificate in packages/math reaches the program's
    file only through a merge step in the harness: the declarations of both files (spec, src, app, mono) must come first,
    then the obligations, and the obligation numbers and the rule references of the program must be shifted by the count of the
    library. The kernel keeps the whole check (no copy of the certificate in rux.rux), but the merge is a new harness step,
    and it has to be written and tested before any `use` can be accepted.
(b) The instance of R11 takes a variable name for W (D-P14). `use fib_mono(i)` is such an instance. The upper bound of fib
    needs instances at a term (for example W = 35 - m in an induction on m), which the IR does not have (D-P34 (b)).
(c) The lemma statement of a file is checked against the program's source only by the kernel (the goal of R11 must equal the
    renamed goal of its BODY). That is sound, but the BODY of R11 must be an accepted R3 certificate of the same file, so
    the merge of (a) is needed before the first `use` can even be refused for the right reason.

Item 3 (R3 and R11 producers for fib_iter's invariant). OPEN. The generator has no R3 emitter (no `rule R3` in rux.rux), and
the invariant `a == fib(i) && b == fib(i + 1)` also needs (2) and the entry congruence (item 1). The loop itself needs an
upper bound on fib(i + 2) for the overflow of a + b (|operand| <= 2^24). A linear invariant cannot give it: fib grows
exponentially, so no bound L(i) = d + c*i is preserved by a + b. The bound has to be a bounded forall over fib, by R4 or by
an R3 induction with R11 at a term (D-P34 (b), (c)). Not written.

Item 4 (D-P29, state-aware spec atoms; the cap raise to 3550 as D-P32). NOT MET; stopped with the number (the brief's rule).
- A probe found that the current generator refuses a region read in a spec body: the base cases of a spec fn must be integer
  literals and the step must be an integer combination of f(n - 1) and f(n - 2) (K_SPEC_SHAPE). `bad_spec_region.rux` (in
  the new .gerr test, D-P35) shows the refusal. So the state-blind app atom of run 14 is NOT reachable today: no spec atom
  depends on the state of a region. D-P29 is needed only when the shape is extended. The "unsound case" of run 14 is a
  design argument, not an existing hole.
- The extension needs, each part not written: (i) the front end: a spec body with a cell term (`return cellv(n - 1) +
  bal[n - 1]`) and a single-parameter total over a region; (ii) the kernel: R9 with a cell term (the spec record C1, C2, C0 is
  over app atoms only), 100 to 150 lines (the run 14 estimate, not measured); (iii) the state versions of D-P29 in the
  generator (app atom keyed by the region version, cell atom keyed by region, version and index form); (iv) the frame claim
  total(R', n) - total(R, n) = [a < n] * (new - old) per store, an R3 induction over n with a case split on the store index,
  which has no emitter (see item 3). Items (i) and (iv) are not counted in run 14's estimate.
- The cap: D-P32 (3400 to 3550) is NOT applied. A cap is raised for a rule that exists; no rule uses the new 150 lines yet, so
  raising it now would only add trusted-budget room for nothing. TCB +0. The cap stays at 3400 (D-P17), 115 lines left.
- Gate NOT MET: no total() program, no ok_ledger_n, no mutant with the same atom.

Item 5 (B4, REQ-002 for n accounts). BLOCKED by item 4. No B4 case added; the REQ-002 row of biz spec/evidence.md names the
blocker of this section (biz commit in the rux-proof-b3 branch, see the report). Biz gates unchanged and green.

Item 6 (B6, two currencies). BLOCKED by items 5 and 4. Not started.

Item 7 (mono trust, R13). DONE as a record (the brief's item): the risk is in D-P26, D-P33 below. No check written, per the brief.

Item 8 (E, two-word tableau). DEFERRED, unchanged (D-P30, D-P31). No code.

Item 9 (budget). DONE, measured: rux/proof/oblig.rux 3285 lines, cap 3400 (D-P17), 115 lines left. No rule added.

New decisions of run 15 (TCB effect; none adds kernel code):
- D-P32 (item 4, the cap 3550): NOT applied (see item 4). Cap 3400. TCB +0.
- D-P33 (item 7, the mono risk): the trust of the `mono` pairs (D-M21, D-M32, D-P26) is the only trust of R12 and R13 in
  the pair meaning. The risk is a wrong pair in the generator's ob_mono (rux.rux 13567) or in mono_decls (16042): an R12 or
  R13 proof would then hold for the wrong product. Not checked in the kernel. TCB +0.
- D-P34 (items 1 to 3, the fib lemma pipeline): the next steps in order, with the gate of each: (1) the entry congruence of
  D-M41 (a) (a variable index equal to a constant by the hyps, the atom of fib(0) declared); (2) a term instance for R11 (an
  IR form with a linear term W, the kernel checks `1*W >= 0` as a hyp, TCB estimate about 40 lines, not written); (3) the merge
  step of the harness (a), with the obligation numbering of D-P28; (4) the upper bound chain fib(k) <= fib(36) for k <= 36
  (R3 on the distance, R11 at a term); (5) the R3 emitter for ok_fib_iter's invariant. TCB +0 now; the rule of (2) is charged
  when written (D-P17: at most 300 lines).
- D-P35 (item 4, the current shape): a region read in a spec body is refused by the generator (K_SPEC_SHAPE). The guard test
  is rux/tests/proof/bad_spec_region.rux with its .gerr: it must change on purpose when D-P29 is implemented. TCB +0.
- D-P30 (E deferred) and D-P31 (two-word tableau deferred) stand. TCB +0.

Test added: rux/tests/proof/bad_spec_region.rux (+ .gerr, the generator's refusal). check_proof 136/0 (was 135/0).

## 24. Status after run 16 (brief-unified-8: items 1 to 9; start commit 7525a52; commits 7d5e005, 0eb8f13)

Kernel 3473 lines (cap 3550, D-P32 approved; raised only if needed, not raised yet since 3473 < 3550 is inside the cap).
check_proof 151/0. Full compiler gate set green (check_rux 240/0, check_vfy 217/0 + 684/0 + 4/0, check_x64 291 same + fixpoint,
check_cli 115 same, check_summary 1069 same, check_bench 83 same, tier0 30/0, tier0_f64 20/0, bootstrap stage 2 == stage 3).

- D-P36 (R11 at a linear form W, item 4): R11 takes W as a canonical linear form; the kernel checks W >= 0 as a hyp and
  substitutes W for the variable (ob::substlin, refuses if W contains the variable). TCB about +69 lines (R11, substlin, canon).
- D-P37 (R9 base at any constant index, item 3 entry): evalspec computes F(c) from the spec record; LIMIT and EVAL_MAX=1024 bound it.
  TCB about +35 lines. Consequence: fib(36) <= 2^24 is checkable by evaluation; fib(37) is refused.
- D-P38 (R9 congruence with a constant second index): the value fact (B - V >= 0, and V - B >= 0) enters the certificate
  (ext 1, nh + 5 coefficients). TCB about +40 lines.
- D-P39 (R9 base with names in the goal; R11 on a bounded forall body): the base rule allows plain names, gives facts only
  per app term, and checks that the names cancel (this check was missing before: a soundness gap, now refused by test
  mutant r9_leftover_name). R11 on an R4 body needs HI - 1 - W >= 0 as a hyp (upperdom). TCB about +25 lines.

Item status (brief-unified-8):
- 1 cap: DONE, no raise needed (3473 <= 3550).
- 2 certificate merge (`use` of packages/math .oblig, missing-file refusal): NOT STARTED. OPEN.
- 3 entry congruence: DONE in the kernel and generator (ob_r9_entry_try). All entry obligations of the probe ok_fib_iter
  are accepted. A committed program test for it is OPEN.
- 4 term instance for R11: DONE (accept inst_term, mutants inst_term_no_hyp/_var/_goal; accept inst_fib_mono at 1*i).
  Also accept inst_r4 (R11 on a bounded forall) and mutants inst_r4_no_upper, inst_r4_goal.
- 5 upper bound chain and R3 emitter: PARTIAL. The kernel side (R4 + R11, R9 base/cong with values) is in place.
  The generator does not yet emit R11 for an R4 body, and the table lemma fib(v) <= M for v in [0, 36] is not written.
  Probe ok_fib_iter: 18 obligations, 2 refused ("loop invariant may not be preserved by the loop body"): the bound of
  a + b is missing. The brief's n <= 34 accepted / n <= 90 refused gate is NOT MET. The brief's R3-based chain is replaced
  by the table lemma (a case split plus R4 plus R9 values), as decided in run 16.
- 6 region reads in spec bodies (D-P29/D-P35): NOT STARTED. Estimate: the kernel needs cell terms in R9 (100-150 lines); the
  front end must change bad_spec_region.rux/.gerr on purpose. OPEN; it was not reached in this run.
- 7 biz B4 (REQ-002, n accounts): BLOCKED by item 6. Not started. Biz repo not touched.
- 8 biz B6 (two currencies): BLOCKED by item 7. Not started.
- 9 existential (D-P30) and two-word tableau (D-P31): DEFERRED, TCB +0. mono trust (D-P33) stays, risk recorded.

Next steps in order: (a) generator: emit R11 for an R4 body at the loop index (ob_r9-style dispatch); (b) table lemma in
packages/math; (c) invariant with bounds on a and b, which makes the preservation obligations provable; (d) item 2 merge of
`use` certificates; (e) item 6, then items 7 and 8.

## 25. Status after run 17 (brief-unified-9: items 1 to 7; start commit 0eb8f13 (f3de659 docs); commit d787cad)

Result in one line: the fib bound table (packages/math/fib_bound, D-P40) and the `use` merge (rux/proof/merge_use.sh,
D-P41) are in, with tests at the IR level. The kernel is unchanged at 3473 lines (cap 3550, not raised: no rule added).
The source-level gate of ok_fib_iter (n <= 34 accepted, n <= 90 refused) is NOT MET; the region-state work (item 3) is NOT
STARTED, so the business items 4 and 5 are blocked.

Item 1 (table lemma for the bound, D-P40). PARTIAL.
- DONE: packages/math/fib_bound.oblig, 74 obligations: for every v with 0 <= v < 37, fib(v) <= 16777216. Binary case split
  (R5) over v, one R9 congruence with a constant index per leaf (value of F(c), D-P37), R4 at the root. Accepted, `proved 74`.
  Tight at fib(36) = 14930352 (M = fib(36) accepted, M - 1 refused). Over v < 38 refused at v = 37.
  Producer: packages/math/gen_fib_bound.py (outside the TCB; check_proof checks its output is the file).
- NOT DONE: the source gate. The probe ok_fib_iter (tmp/probe) still refuses 2 obligations (13 and 14, the invariant step
  b' = a + b = fib(i+2)). Findings: (a) the generator has ob_r9_rec_try (kind 11, fib(L+2) = fib(L+1) + fib(L) with L >= 0
  in the window), but the window of obligations 13/14 holds no inv/guard fact `1*i >= 0`, so the recurrence is not emitted;
  (b) the generator emits no overflow obligation for `a + b`: a function without a contract gets no obligation at all
  (probe add2, no output), and in ok_fib_iter only `i + 1` is checked (25:11). So the bound on a + b is not the blocker that
  the brief names; the blockers are the window of (a) and the source form of `use` for a library lemma (not in the parser).
  Next steps: fix the window (a) and decide the overflow obligation of a + b (b) as a generator decision, then the `use` form.

Item 2 (certificate merge, D-P28 / D-P41). PARTIAL: the harness and its refusals are DONE; the source form is OPEN.
- DONE: rux/proof/merge_use.sh LIBDIR NAME... < program.oblig. Declarations of all files are merged (a same-name
  declaration must be the same line), library obligations come first, every rule reference is shifted by its file offset
  (R2, R3 incl. pair, R4, R5, R11, R12), `@NAME` refers to the claim (last obligation) of a used library. A missing file, a
  conflicting declaration and an unused `@NAME` are refused (exit 1, no output). The merge is outside the TCB.
- Tests (rux/tests/proof/merge): fib_iter_bound (R11 at W = i + 2 on the table, and R11 on fib_nonneg at W = i): merged
  81 obligations, `proved 81`. fib_iter_bound_90 (i <= 89): refused by the kernel at the bound obligation. missing_use,
  decl_conflict, unused_ref: refused by the merge (.merr).
- OPEN: the source `use NAME(args)` for a library lemma (the parser only knows the square lemma of D-P25), and the generator
  emission of R11 with W from the source. The R11 instance hyps (1*W >= 0 and HI - 1 - W >= 0) are literal hyps, so the
  generator must emit them; they are tagged inv, so `assume` prints them (no silent trust).

Item 3 (region read in a spec body, D-P29 / D-P35). NOT STARTED, OPEN. Estimate unchanged from run 15: kernel cell terms in
R9 (100 to 150 lines), state versions in the generator, and the frame claim as an R3 induction with a case split (no emitter).
The cap 3550 is approved (D-P32) but not needed yet (3473 is inside 3400+). bad_spec_region.gerr is NOT changed (not reached).
The gate (total() before/after a write, mutant, ok_ledger_n for n in 4..10) is NOT MET.

Item 4 (B4, REQ-002 for n accounts). BLOCKED by item 3. Biz repo not changed.
Item 5 (B6, two currencies). BLOCKED by item 4 and item 3. Not started.
Item 6 (existential D-P30, two-word tableau D-P31). DEFERRED, unchanged; mono trust (D-P33) stays, risk recorded (D-P33).
Item 7 (cap). The cap 3550 is approved, not raised (3473 lines, D-P32). No rule uses the extra room yet.
Note: brief-unified-9 lists 7 items; its final-report template says "items 1 to 8". Reported here as 1 to 7 (no item 8 exists).

New decisions of run 17 (TCB effect):
- D-P40 (item 1): fib_bound table, the claim for v in [0, 37) with M = 2^24. Uses only the existing rules R4, R5, R9 (cong
  with value facts). TCB +0 (no kernel line). The table's correctness is the kernel's check, not the producer's.
- D-P41 (item 2): the `use` merge is a harness step outside the TCB; refusal of missing files and of conflicting
  declarations. Program-side references use `@NAME`, which the merge resolves; a wrong number can only make the kernel refuse.
  TCB +0. Risk recorded: the R11 instance hyps (1*W >= 0, HI-1-W >= 0) are literal hyps of the obligation; when the
  generator emits them as inv they are printed by `assume`; a guard tag would be silent (the generator must not do that).

Gates (measured at the end of run 17, tree d787cad + this section):
check_proof 160/0 (was 151/0; +9: generator check, fib_bound listed, 2 mutants, 5 merge tests); check_rux 240/0;
check_vfy 217 same / 0 diff, mutants 684 same / 0 diff, rux mutants 4 same / 0 diff; check_x64 291 same, fixpoint ok
(318470 bytes); check_cli 115 same / 15 unsupported; check_summary 1069 same / 140 unsupported; check_bench 83 same / 11
unsupported; tier0 30 same / 0; tier0_f64 20 same / 0; bootstrap stage 2 == stage 3 (asm 391009, vfy 506997, x64 318470).
Business (biz rux-proof-b3, no change this run, run with RUX/RULC/OBLIG set to the built binaries): check.sh pass=7 fail=0;
check_proof.sh pass=2 fail=0; check_assumptions ok.

## 26. Status after run 18 (brief-unified-10: items 1 to 6; start commit 02bb9d0; commit 29b7693 (fib from source))

Result in one line: the source gate of ok_fib_iter is MET (a program with `use fib_bound` and `use fib_nonneg` in its header
is proved for n <= 34 and refused at the bound obligation for n <= 90), with D-P42 (generator) and D-P43 (harness). The kernel
is unchanged at 3473 lines (cap 3550, not raised). Region reads (item 3) are OPEN and stopped at the cap, so items 4 and 5
(business) are BLOCKED, as in run 17.

Item 1 (source gate for fib, decision 1 of brief-unified-10). DONE.
- The generator emits the sum a + b of two windows F(L) = a, F(L + 1) = b (a Fibonacci spec) as F(L + 2) (D-P42): it writes
  the lemma instances at W = L + 2 (kinds 12, 13 for the bounds W >= 0 and HI - 1 - W >= 0, then rule R11 on the library
  claim), and then the bounds of the sum (kind 5). The instance goals become facts of the window.
- The side fact `1*i >= 0` of the R9 recurrence is found in the whole fact list (the window of the last 64 facts lost it at
  the end of the body), and a second, explicit R9 selection is tried after the selection by relation (ob_r9_explicit): the
  facts whose symbols all lie among those of the goal, the side fact and the atoms of the recurrence, closed through the
  equalities of the window. At most 13 hyps (ob_cert9 limit). The explicit selection runs only with a header `use` (G_USEN),
  so programs without a use keep the selection of run 17 (test relation, D-M34, unchanged).
- Gates: `ok_fib_use` (requires 0 <= n && n <= 34, `use fib_bound`, `use fib_nonneg`): `proved 104`.
  `bad_fib_use_90` (n <= 90): refused, `lemma argument may be at or above its bound` at 24:15 (the bound obligation).
  `bad_fib_nouse` (the same program, no use): refused as before (the loop invariant is not preserved, D-M14 unchanged).
- Deviation (recorded): the brief's decision 2 writes the instance as `use NAME(args)` in requires. Not implemented: the
  instance is generated at the recurrence (the lead's decision 1 says so: "the fact fits(a + b) follows from the R11 instance
  of fib_bound at i + 2"). A requires conjunct cannot refer to the loop variable i, so a user-written instance form would need
  an invariant or statement form (a parser change), which is not needed for the gate. Not built.

Item 2 (certificate merge, the source form of `use`, D-P28 / D-P43). DONE for the gate; the instance form is as item 1.
- The header `use NAME` (item level, parse_usefile) names a library; the harness (rux/check_proof.sh) reads the names
  from the program and merges packages/math/NAME.oblig with rux/proof/merge_use.sh before the kernel.
- Gates: `bad_use_missing` (`use fib_missing`): the merge refuses (`merge_use: use of a missing lemma file fib_missing.oblig`,
  NAME.merr). A wrong argument: the mutant `mutants/fib_use_arg` (the R11 instance at W = i + 3 instead of i + 2) is refused
  (its goal is not the claim renamed at W), and `bad_fib_use_90` refuses a domain argument at the source level.

Item 3 (region read in a spec body, D-P29 / D-P35). OPEN, STOPPED AT THE CAP (brief rule: stop and report the number).
- Not written: no kernel line, no generator change, no change to bad_spec_region.rux / .gerr (the guard test is still the
  refusal of run 15).
- The number: the kernel is at 3473 lines, the approved cap is 3550, so 77 lines are free. The design estimate (D-P29, run 14
  and 15, not measured) is 100 to 150 kernel lines for the R9 cell term plus the state versions, and the frame claim (item
  (iv) of run 15) needs an R3 induction over n with a case split on the store index, which has no emitter yet. So the
  change would exceed the cap by at least 23 and at most 73 lines, before the front end (a spec body with a cell term).
- The business gate (ok_ledger_n for n in 4..10) needs the frame claim, so it is not reachable under the current cap.

Item 4 (B4, REQ-002 for n accounts). BLOCKED by item 3. Biz repo not changed (no B4 case written).
Item 5 (B6, two currencies). BLOCKED by items 4 and 3. Not started.
Item 6 (existential D-P30, two-word tableau D-P31). DEFERRED, unchanged. mono trust (D-P33) stays, risk recorded (D-P33).

New decisions of run 18 (TCB effect):
- D-P42 (item 1): the lemma instances of a header `use` are written by the generator at the recurrence of a sum (rule R11 with
  the bounds of the argument as obligations). The claims of fib_bound (HI = 37, M = 2^24) and fib_nonneg are a table in the
  generator (rux.rux, LEM_FB_HI, LEM_FB_M, the R11 variable of each library); a claim that differs from the library file is
  refused by the kernel (rule R11: the goal must be the renamed goal of the body). Policy: with a `use` of a lemma, the sum
  of two windows F(L), F(L + 1) is obligations, so an unprovable bound refuses the program; without a use the opaque value of
  D-M14 is unchanged (no program refused for it). The explicit R9 selection (ob_r9_explicit) only with a use. TCB +0.
  Risk: the generator's claim table is outside the trusted base; a wrong table can only make the kernel refuse.
- D-P43 (item 2): the header `use NAME` is read by the front end (parse_usefile, bit 1 fib_bound, bit 2 fib_nonneg) and by the
  harness (check_proof.sh greps the names, merge_use.sh merges, NAME.merr for a missing file). Both outside the TCB. TCB +0.

Gates (measured at the end of run 18, tree 29b7693 + the design section; kernel 3473 lines, cap 3550):
bootstrap stage 2 == stage 3 (asm 391009, vfy 506997, x64 318470); check_proof 165/0 (was 160/0; +5: ok_fib_use,
bad_fib_use_90, bad_use_missing, bad_fib_nouse, mutant fib_use_arg); check_rux 240/0; check_vfy corpus 217 same / 0 diff, mutants
684 same / 0 diff, rux mutants 4 same / 0 diff; check_x64 291 same, fixpoint ok (318470); check_cli 115 same / 15 unsupported;
check_summary 1069 same / 140 unsupported; check_bench 83 same / 11 unsupported; tier0 30 same / 0; tier0_f64 20 same / 0.
Business (biz rux-proof-b3, no change): check.sh pass=7 fail=0; check_proof.sh pass=2 fail=0; check_assumptions ok.

## 27. Status after run 19 (brief-unified-11: items 3 to 5; start commit 17700a0; no kernel or generator line changed)

Result in one line: the lead's cap raise is recorded (D-P45: oblig.rux cap 3550 to 3650, kernel 3473, 177 lines free, TCB +0).
Item 3 (region read in a spec body) is OPEN: measured in this run, it needs a change of the verification-condition model of
regions in the generator, which the design did not count (D-P44). Nothing was written for it, so it is not partly built.
Items 4 and 5 (business) are BLOCKED by item 3, as in runs 15 to 18. The gates are unchanged (see the end of this section).

Item 3 (D-P29 / D-P35). OPEN. Findings of this run, from the code (not from the run 14 estimate):
- The generator's VC model of a region is a row table (rux.rux, rx::ob_cell_put at 14250, rx::ob_cell_get at 14265). A store
  records (region, index row, value). A read at a different row, or at a symbolic index that is not the row of the last store
  of that region, gives an opaque value (rx::ob_index at 14280 calls rx::ob_opaque). So no atom stands for "the value of R[k] in
  state v", and two states of one region cannot be related at all.
- The kernel accepts the hypothesis tag 5 `cell` (oblig.rux tag_at at 680, D-M17), but the generator never emits it (no
  `G_OBTAG = 5` in rux.rux). So the frame fact "a store to s leaves R[k] unchanged for k != s" has no source today.
- The frame claim total(R') - total(R) = [s < n] * d is not linear in n. An R3 induction (base at 0, D-M19) carries only a
  claim that is linear in its variable, so it cannot carry the indicator. The proof must split on s against n first (R5), then
  prove each side by induction; the side s < n needs an induction that starts at s + 1, which R3 (base at 0) does not express.
- The design's kernel part (D-P29 (b) and (c): R9 with a cell term, 100 to 150 lines) is not the whole cost. The new parts are:
  (i) versioned cell atoms in the IR (the atom of R[k] in state v, with its index form as argument, so that appvar and the
  substitution of R3 see the dependence on the variable); (ii) the generator's VC model of regions, which gives such atoms for
  symbolic indices and the frame facts per store (replacing the row table of ob_cell_put for the cases that matter); (iii) the
  frame claim with its split and its offset induction (kernel, not counted before). Estimate, NOT measured: kernel 140 to 230
  lines (the cap has 177 free, so the kernel part may fit, but not with margin); generator 300 to 500 lines in rux.rux. The
  generator change alters the bootstrap fixpoint (check_x64, stage 2 == stage 3), so every step must be gated on it.
- Gate of item 3 (not met): the guard test bad_spec_region.gerr is NOT rewritten (the refusal is still the generator's, run 15),
  no mutant with a cell atom, no ok_ledger_n for n in 4..10. Nothing in the proof gate changed.

Item 4 (B4, REQ-002 for n accounts). BLOCKED by item 3. The biz repo is not changed: REQ-002 in spec/evidence.md names the
blocker (run 15 text, still true). The runtime check for 3 accounts stands (runtime-checked).
Item 5 (B6, two currencies). BLOCKED by items 3 and 4. Not started.

New decisions of run 19 (TCB effect):
- D-P44 (item 3, re-scoped): a region read in a spec body needs (i) versioned cell atoms in the IR, (ii) the generator's VC
  model of regions for symbolic indices, (iii) the frame claim by a split on the store index and two inductions (one of them with
  an offset). Replaces the estimate of D-P29 (100 to 150 lines) for the kernel part only. Not built. TCB +0 now; each part is
  charged when written (D-P17: at most 300 lines per rule). Next step (recommended, for the lead to confirm): first the kernel
  rule for the cell atom and the frame split on the IR alone, with hand-written .oblig tests (accept and mutants), before the
  generator changes. Risk: the generator part is the larger one and is not measured.
- D-P45 (lead's decision, D-P32 extended): the cap of rux/proof/oblig.rux is 3650 lines (was 3550). Kernel 3473 lines, so 177
  lines are free. No script enforces the cap (checked: no reference to 3400 or 3550 outside the design doc and two unrelated
  tools). TCB +0 in this run: no kernel line was written.

Gates (measured at the end of run 19, tree 17700a0 with this section; bootstrap run, then each gate):
bootstrap stage 2 == stage 3 (asm 391009, vfy 506997, x64 318470); check_proof 165/0 (run 18: 165/0, unchanged); check_rux 240/0;
check_vfy corpus 217 same / 0 diff (source-only 84), mutants 684 same / 0 diff, rux mutants 4 same / 0 diff; check_x64 291 same,
fixpoint ok (318470); check_cli 115 same / 15 unsupported; check_summary 1069 same / 140 unsupported (the script prints one "cannot
open" line per unsupported case (140 lines, the missing .rul inputs of this tree); the counts are the run 18 counts); check_bench 83 same / 11 unsupported;
tier0 30 same / 0; tier0_f64 20 same / 0.
Business (biz rux-proof-b3 at 7f1a7d6, no change): check.sh pass=7 fail=0; check_proof.sh pass=2 fail=0 (kernel built to the job
tmp dir and passed as OBLIG; check_proof.sh needs it); check_assumptions ok.

## 28. Status after run 20 (brief-unified-11, D-P44 step 1; start commit 2077998; kernel commit c8df57c)

Result in one line: step 1 of D-P44 is DONE in the kernel (declarations `cell` and `store`, rule R14, one accept test, 16 mutants).
The kernel is now 3757 lines, 107 over the cap of 3650 (D-P45). That overrun is NOT resolved: the cap needs the lead's decision
(see "Cap" below). Step 2 (the generator, rux/rux.rux) is OPEN and was not started. Items 4 and 5 stay BLOCKED by item 3.

Step 1 (kernel, IR only). Added to rux/proof/oblig.rux (+284 lines; 3473 to 3757):
- Declarations after the mono lines, cells before stores (ob::cell_line, ob::store_line, printed by --print):
  `cell NAME REG VER LIN` (NAME is the atom REG[LIN] in state VER), `store REG V W S LIN` (REG written at the index name S with
  the value LIN, from state V to W = V + 1; one store per (REG, V)).
- Rule `rule R14 CASE DIR OLD NEW` (kind K_R14, ob::parse_r14, ob::r14, ob::hyp_is). CASE 0 (K < S) and 1 (K > S) need the case
  fact as a hyp (S - K - 1 >= 0, resp. K - S - 1 >= 0); CASE 2 (K = S, the write) needs K - S >= 0 and S - K >= 0. OLD is at the
  version V of the store, NEW at W, both in the same region with the same index form K. The goal must be identically NEW - OLD
  (frame) or NEW - VAL (write) for DIR 0, and the negative for DIR 1 (exact sum, xzero). The store is not checked against source.
- Not in step 1: the same-index frame (K = S) is not refused by a shape check (run 20 dropped it). It is accepted only when the
  hyps are contradictory, which is vacuous, so it is sound.

Tests (rux/tests/proof): accept/r14_frame (four obligations: frame with K < S and K > S, write in both directions; `proved 4`;
the round trip is byte for byte). mutants/cell_* and store_* (16): same atom before and after the store (cell_same_atom), the same
version (cell_version_same), NEW at another version (cell_store_version), another region (cell_region_other), another index form
(cell_index_other), frame without the case fact (cell_frame_no_case), strict goal (cell_frame_strict), write with one index hyp
(cell_write_one_hyp), write with the wrong value (cell_write_wrong_value), undeclared cell (cell_undeclared), bad CASE (cell_bad_case),
cell after store (cell_after_store), duplicate cell (cell_dup), cell without a form (cell_no_form), store with W != V + 1
(store_bad_version), duplicate store (store_dup).

TCB (D-P17, at most 300 lines per rule), measured with awk on the file:
- the rule R14: parse_r14 28 + r14 33 + hyp_is 25, plus its dispatch, rule_kind test and print branch (about 22): about 108 lines.
- the declarations, which are not a rule: cell_line 22, store_line 25, print_cells 35, cell_index 11, store_index 11, decl_nat 7,
  tokn 6, putname 4, item branch and constants and strings about 30: about 150 lines. They are charged here, under D-P46.
- D-P46 (decision of run 20, recommended): the cell and store lines and R14, +284 lines of oblig.rux. Trust: the meaning of a
  cell or store line (and so the frame of a store) is trusted, as for mono (D-P26); the kernel checks the use of the frame, not
  the source. The generator is to write these lines; until it does, no obligation uses them.

Cap (D-P45, lead's decision). oblig.rux is 3757 lines, the cap is 3650: over by 107. The room was 177 lines. Compacting the code
(one-line ifs, shared helpers, no same_idx check) reached 284 added lines; the rule and the declarations do not fit in 177 without
removing the print of the declarations, which the round trip of the accept test needs. The overrun is not hidden and not decided
here. Choices for the lead: (a) raise the cap to 3760 (D-P45 extended), or (b) a smaller declaration form, to be designed.

Step 2 (generator, OPEN, not started). Finding from the code (rux/rux.rux, rx::ob_cell_put at 14250, rx::ob_cell_get at 14265):
a read R[k] at a version V cannot be one linear form. Its value is VAL when k = S (the write) and R[k] at V - 1 when k is not S
(the frame), so the generator must split the verification condition by the case of k against S (like R5) and carry the case fact
into each branch, and emit the cell lines, the store lines, and R14 instances per read. D-P44 (ii) did not count this split. The
line count of this part is NOT measured (the stop rule of the brief, 500 lines of generator, was not reached because nothing was
written). The bootstrap is unchanged: stage 2 == stage 3, sizes below.

Gates (measured at the end of run 20, tree c8df57c plus this section; bootstrap run first, then each gate):
bootstrap stage 2 == stage 3 (asm 391009, vfy 506997, x64 318470); check_proof 182/0 (165 before, plus 1 accept and 16 mutants);
check_rux 240/0; check_vfy corpus 217 same / 0 diff, mutants 684 same / 0 diff, rux mutants 4 same / 0 diff; check_x64 291 same,
fixpoint ok (318470); check_cli 115 same / 15 unsupported; check_summary 1069 same / 140 unsupported; check_bench 83 same / 11
unsupported; tier0 30 same / 0; tier0_f64 20 same / 0.

Item 3 (D-P29 / D-P35): OPEN. Step 1 of D-P44 is in the kernel only. The gate of item 3 is not met: bad_spec_region.gerr is still
refused by the generator (run 15), no generator change, no ok_ledger_n for n in 4..10.
Item 4 (B4) and item 5 (B6): BLOCKED by item 3, as before. The biz repo is not changed.

## 29. Status after run 21 (brief-unified-11, D-P44 step 2, straight-line part; start commit d943114; commits f9c28b5, e5621a0)

Result in one line: step 2 of D-P44 is PARTIAL. The generator writes the cell and store lines and one R14 obligation per
direction for each frame of a region read, for straight-line code (not spec bodies). The spec gate (ok_ledger_n, the rewrite
of bad_spec_region.gerr) is OPEN: it needs kernel rules that are not in the cap (see "Spec gate" below). The kernel is 3788
lines, cap 3800 (D-P45 extended by the lead): 12 lines free.

What the generator does now (rux/rux.rux, rx::rf_* at the ob_index and ob_cell_clear points; +392 lines, 3 changed):
- Region versions. A region has a current version (OB_RV). A plain store R[S] = VAL (S a variable, the row 1*S) gives the
  store record (R, V, V + 1, S, VAL) and moves R to V + 1. Any other store gives R a fresh version (rf_havoc1).
- Fresh versions are never reused: rf_havoc moves a counter by RF_STEP = 64, so the versions of one chain (at most
  RF_STORE_MAX = 32 records) cannot meet a later fresh one. Fresh versions come at function start (oblig_fn), at every call
  (ob_call), at every branch end and at every loop head and end (ob_cell_clear, which now also calls rf_havoc).
- A read R[k] (emit = 1 only; contracts and invariants are emit = 0) first tries the old row table (ob_cell_get, D-M12). If that
  gives nothing, rf_read walks the store records back from the current version, at most RF_DEPTH = 4 stores:
  - the store index S is the index of the read (rf_var_of(k) == S): the cell is VAL. R14 CASE 2 (two obligations, goals
    NEW - VAL and VAL - NEW), with a zero fact pushed for the two hyps K - S >= 0 and S - K >= 0 (both the zero form);
  - else the case fact of k against S is a hyp of the window (the last 64 facts, rf_case): S - k - 1 >= 0 gives CASE 0,
    k - S - 1 >= 0 gives CASE 1. Two R14 obligations (goals NEW - OLD and OLD - NEW), then the two facts (tag cell);
  - else the read is opaque (no split, see "Not done").
- Each R14 obligation (rf_print) has every fact of the window as hyps (so the case fact is among them) and the rule line
  `rule R14 CASE DIR OLD NEW`. Cell atoms are records (rf_cell: symbol, region, version, a copy of the index form; at most 64).
- The header prints the cell lines, then the store lines (rf_decls), after the mono lines, as the IR requires (D-P46 order).
- Region names are checked (rf_name_ok): a generated region or a name with a dot is not framed (no record, no cell).

Kernel (rux/proof/oblig.rux, D-P47): ob::cells_backed (25 code lines) refuses an obligation with a hyp tagged cell unless
an accepted R14 obligation earlier in the file has that goal (the same form, ob::lineq). Before this run a cell hyp was taken
with no check (tag 5 is not printed as an assume), so a generator could state any cell fact. The check closes that. The
cell and store lines themselves keep their trust (D-P46): their meaning is trusted, the use is checked.

Decisions of run 21:
- D-P47 (recommended, applied): the generator frame links above (straight-line only), and the cell-hyp link check in the
  kernel. TCB: the kernel check 25 code lines + 3 lines of the call in check_all, about 30 lines of kernel (the R14 rule of
  D-P46 is unchanged). The generator is not in the TCB (D-P10); its store and cell records are trusted in meaning (D-P46).
  Cap: oblig.rux 3757 to 3788 lines (cap 3800, lead's D-P45 extended); 12 lines free.
- D-P48 (test change, applied): accept/tags.oblig had an unproved cell hyp (1*u) on the goal 0 >= 0; the new link check
  refuses it. The hyp is removed (rule R1 with four numbers), the assume lines are unchanged. The cell tag keeps its
  coverage in accept/cell_link (linked, with the two R14 obligations) and mutants/cell_unbacked (refused). Not a golden.

Not done (step 2 gaps, stated in full):
- No R5-style split by k against S: a read whose index has no case fact in the window is opaque. The program's own guards
  (if k < s, requires) give the case facts; a read in a branch that does not carry the fact stays opaque (sound).
- The spec gate is OPEN. ok_ledger_n (a region read in a spec body, total(R, n) for n in 4..10) needs (i) state-indexed spec
  atoms (the atom of total at version V), (ii) the R9 unfolding with a cell term, and (iii) the offset induction of the frame
  (D-P44 (iii)): the kernel has none of them. Estimate (run 19, not measured here): 140 to 230 kernel lines; the cap has 12.
  Stopped here, as the brief says: a blocker for the lead (cap and rules), not a change to the gate. bad_spec_region.gerr is
  NOT rewritten: the generator still refuses a region read in a spec body (K_SPEC_SHAPE, unchanged).
- Item 3 (D-P29 / D-P35): OPEN, as before. Item 4 (B4) and item 5 (B6): BLOCKED by item 3. The biz repo is not changed.

Tests (rux/tests/proof, check_proof.sh 190 pass / 0 fail; run 20: 182):
- ok_frame (k < s: frame at CASE 0, then the write at k), ok_frame2 (k > s: CASE 1, then the write): both accepted, 17 obligations
  each, the same assume lines as their requires.
- bad_frame_call (a call between the stores; the callee may write any region): refused (ensures). bad_frame_nocase (no case
  fact): refused (ensures). The read is not known in either case, as it should be.
- accept/cell_link (two R14 frames and one use with cell hyps, proved 3), mutants/cell_unbacked (a cell hyp with no R14: refused
  with the file's own text).
- check_proof.sh, two generator copies (mkgen): rf-case (the case of K > S taken for K < S) must not prove ok_frame2; rf-same (the
  frame takes the cell of the store's own version, so the atom before and after the store is one atom) must not prove ok_frame.
  Both are refused, as the gate requires. The kernel mutant cell_same_atom (D-P46) is unchanged.

Gates (measured at the end of run 21, tree f9c28b5 + e5621a0, bootstrap run first, then each gate):
bootstrap stage 2 == stage 3 (asm 391009, vfy 506997, x64 318470, unchanged); check_proof 190/0 (165 minimum; run 20: 182/0);
check_rux 240/0; check_vfy corpus 217 same / 0 diff (source-only 84), mutants 684 same / 0 diff, rux mutants 4 same / 0 diff;
check_x64 291 same, fixpoint ok (318470); check_cli 115 same / 15 unsupported; check_summary 1069 same / 140 unsupported (the
140 "cannot open" lines are the missing .rul inputs of this tree, as in run 19); check_bench 83 same / 11 unsupported;
tier0 30 same / 0; tier0_f64 20 same / 0.

Open for the lead:
(a) the spec gate needs a kernel part of 140 to 230 lines beyond the 12 free: choose a cap (3950 or more) and let it be built in
    a later run, or accept the spec gate as a separate project (the business items 4 and 5 stay blocked).
(b) the R5-style split (the design's step 2 wording) is not built: the straight-line frames use the program's own case facts.
    Decide if reads whose case is unknown should be split by the generator (more obligations, no kernel change).

## 30. Status after run 22 (brief-unified-11, ok_ledger_n, kernel part; start commit 5961a14; STOPPED at the cap)

Result in one line: the kernel part of the spec gate is written and tested (region app sums `rapp`, rule R15, constant store
indices). The kernel is 3973 lines, 23 over the cap of 3950 (D-P45 extended by the lead), so the run stopped as the brief says.
The generator is NOT started: no spec shape, no split of k against S, bad_spec_region.gerr NOT rewritten. Items 3, 4 and 5 stay
OPEN / BLOCKED. The commit is local, not pushed (the gate of the spec is not met).

Decision of run 22 (D-P49, applied in the kernel; lead's decision (2), kernel part):
- A region spec is not a spec record. `rapp NAME REG VER LIN` declares the atom of a spec that sums REG over its argument, at
  state VER and the constant argument LIN (0 to RAPP_MAXN = 16). Its meaning is REG[0] + ... + REG[LIN - 1] of VER (trusted, as
  the cell lines are, D-P46; the generator reads the spec shape). The record is at RAPP_BASE + 4j, a table apart from the app
  table, so R9 never sees a region app.
- `rule R15 DIR APP` (kind K_R15 = 17): DIR 0 the goal is identically APP - sum, DIR 1 sum - APP. The cells are found by their
  declarations (ob::cell_at: REG, VER, constant index), not by the rule line; a missing cell refuses. The accumulators are
  cleared by xzero in every case (no early return after an xadd).
- The unfolding is one step at a constant argument (a sum, no induction): for n <= 10 the frame is per cell (R14), so no offset
  induction is needed. This replaces the "offset invariant" of the brief (decision (2)) for constant n only. A symbolic account
  index (a transfer from a to b) needs an induction over n and a case split per cell: NOT built, the gate uses constant accounts.
- Store lines accept a constant index: `store REG V W 0 LIN`. The record is [REG, V, W, S, LIN, constant] with stride 6 and
  S = -1 for a constant index (STORE_BASE + 6j, RAPP_BASE = 2752 after it). R14 decides the case by the numbers (ob::const_case)
  when the store index is constant and the read index is constant; no hyp is needed.
- cells_backed (D-P47) accepts an R15 goal as the proof of a cell hyp (tag 5), as it accepts R14.

Cap (lead's decision (1), NOT met): the kernel diff is +198 / -13, net +185 (3788 -> 3973). Room was 162 (cap 3950): over by 23.
Compacting the new code by 5 lines (one loop in r15 instead of two, a condition removed) was not enough and every remaining line is
in a rule, a declaration or its printing. The lead decides: (a) raise the cap to 3975 or more (D-P45 extended again), or (b) cut the
constant store index (about 40 lines), which the ledger gate needs (its writes are at constant accounts), so (b) makes the gate
impossible without the symbolic-index induction. The working tree and the local commit hold the 3973-line version.

Tests (rux/tests/proof, check_proof.sh 197 pass / 0 fail; run 21: 190):
- accept/rapp_sum (two cells, the sum in both directions, `proved 2`; the round trip is byte for byte).
- accept/store_const (a write at the constant index 0 with CASE 2 in both directions, and a frame at the constant index 1 with
  CASE 1 in both directions, `proved 4`).
- mutants/rapp_missing (rapp over LIN 3, one cell undeclared: refused), rapp_sum_wrong (the goal misses one cell: refused),
  rapp_version (rapp at state 1 over the cells of state 0: the atom before and after a write is the same atom: refused),
  store_const_value (the value 6 for the write of 5: refused), store_const_case (CASE 0 claimed for 1 > 0: refused).

Not done (generator, OPEN; the brief's stop rule was reached before it):
- the spec shape `if n == 0 { return 0 }, return f(n - 1) + R[n - 1]` (rx::spec_base refuses it today, K_SPEC_SHAPE);
- the rapp atom at the current region version in ob_call (a constant argument), the R15 pair of obligations, the cell atoms of
  each constant index at that version (rf_read walks the stores back; a version with no store needs the base cell, which rf_read
  refuses today, so the requires at function start and the write `bal[0] = bal[0] - 1` read an opaque value);
- the constant index for plain stores (today a store at a constant index is a fresh version: rf_havoc1);
- lead's (3), the split of k against S when no case fact exists (two obligation branches, no kernel change): not built.
  The constant-index test does not need it; a symbolic index does.
- Estimate (not measured): 250 to 350 lines of rux.rux (the cap of the brief is 500).
- bad_spec_region.gerr: NOT rewritten. Its refusal is still the generator's (K_SPEC_SHAPE).
- The gate ok_ledger_n (n in 4..10, the conserving transfer from account 0 to account 1 accepted, the mutant with the same atom
  before and after the write refused): NOT MET. Planned file set: one program per n (7 files), a spec total(n) over bal and the
  requires total(n) == t, ensures total(n) == t.

Tests of the rest (unchanged code paths; the generator is not changed, so the bootstrap fixpoint is unchanged).

Gates (measured at the end of run 22, tree 5961a14 + the kernel change, bootstrap run first, then each gate):
bootstrap stage 2 == stage 3 (asm 391009, vfy 506997, x64 318470); check_proof 197/0 (190 minimum; run 21: 190); check_rux 240/0;
check_vfy corpus 217 same / 0 diff (source-only 84), mutants 684 same / 0 diff, rux mutants 4 same / 0 diff; check_x64 291 same,
fixpoint ok (318470); check_cli 115 same / 15 unsupported; check_summary 1069 same / 140 unsupported; check_bench 83 same / 11
unsupported; tier0 30 same / 0; tier0_f64 20 same / 0.

Business (B4, B6): not touched. The biz repo is not changed; the gate of the spec is not green, so no biz item is claimed.

Open for the lead:
(a) the cap: 3950 is exceeded by 23. Raise it to 3975 (or more), or redesign the constant store (see Cap). Until then the local
    commit is not pushed.
(b) the generator (the next run): the spec shape, the rapp atoms and R15 pairs, the base cells and constant store indices, and
    the split of k against S (lead's (3)). Estimate 250 to 350 lines; the brief's 500-line stop rule is not reached.
(c) the symbolic transfer (a, b symbolic, the induction over n) is a separate design: it is not in this gate.

## 31. Status after run 23 (brief-unified-11, ok_ledger_n; start commit 8c58fe9; commits 9e07dc8, 96d21d2)

Result in one line: a soundness hole of the cell hyps is fixed (D-P51), the region form of a spec fn with rapp atoms and
rule R15 is in the generator (D-P52), and the business B4 and B6 are runtime-checked; the proof gate of ok_ledger_n (n
accounts, symbolic indices) is NOT met (OPEN, the design needs a decision, see below). Nothing is pushed (the gate of the
spec is not green); the commits are local.

Decisions of run 23:
- D-P50 (lead's decision (1)): the cap of rux/proof/oblig.rux is 4000 lines (was 3950). This is the final level. The
  kernel is 3996 lines after D-P51: 4 lines free. The cap is a convention (no script checks it).
- D-P51 (soundness, found in run 23; a fix, not a new rule). A cell hyp (tag cell) was accepted when an accepted R14 proves
  the same goal earlier, but the case fact of that R14 did not have to be a hyp of the obligation that uses it. Found with
  `mutants/cell_scope.oblig`: with i = j, a write changes bal[i], yet an obligation claiming bal[i] unchanged was proved
  (`proved 3`). Now ob::cells_backed also requires ob::case_in(o, jb): the case fact of that R14 (CASE 0 or 1: one hyp; CASE
  2: both hyps; none for a constant store index) is a hyp of the using obligation. accept/cell_link got the case fact in its
  obligation 3 (the test changed on purpose). Kernel +23 lines (3973 to 3996). The generator's own proofs pass unchanged.
- D-P52 (the generator, run 23; item 3 of the brief, the part that is feasible now). A spec fn `if n == 0 { return 0 }` then
  `return f(n - 1) + R[n - 1]` (or the sum the other way) is a region spec (spec_region; no spec line; its record has the
  region at field 7). Its atom at a constant argument LIN (0 to 16) and the version VER of the region at the call is a rapp
  line `rapp NAME REG VER LIN` (rapp_atom; table OB_RAPP, 5 words, 48 atoms, in the gap after OB_SPA, so R9 never sees it).
  The two rule R15 obligations of the atom are written when it is made (rapp_r15, rapp_goal): goal APP - sum and sum - APP
  over the cells REG[0] to REG[LIN - 1] at VER (the cells are made at VER: rf_cell). Their two claims are facts with tag cell
  (rapp_facts). A later use of the atom pushes them again (a clause's window is cut by ob_ens_ret, which keeps the cell facts
  and emits the goals from saved rows, OB_TMP+240). A read of a region at a constant index with no store leading to its
  version is the base cell (an atom, no fact): the base cells of a function start come from this.
  Trust: the shape of the spec fn is checked by the generator (K_RAPP_SHAPE); the rapp atom means the sum (as the cell lines
  mean their cells, D-P46). A non-constant argument is refused (K_RAPP_ARG).
  Size: rux/rux.rux 17703 to 17960 lines (+257; the brief's estimate 250 to 350; the stop rule is 500).
  Not in D-P52: the split of k against S (lead's (3)), the symbolic transfer; see below.

Tests (rux/tests/proof; check_proof.sh 202 pass / 0 fail; run 22: 197):
- accept/ok_region_sum.rux (`ensures result == total(1)`, `return bal[0]`, `proved 6`).
- bad_region_sum.rux (`total(2)` for `return bal[0]`: refused by the kernel, text in .err).
- bad_spec_region.rux (REWRITTEN on purpose: the region is read at n, not n - 1; refused by K_RAPP_SHAPE; before run 23 the
  refusal was K_SPEC_SHAPE for the base case that reads a region, which is still refused, with the old text, by spec_base).
- bad_region_arg.rux (the argument is a parameter: K_RAPP_ARG).
- mutant gen_r15 (check_proof.sh M10: the generator without the R15 pair must not prove ok_region_sum).
- Not claimed: the sum of two unbounded reads (`return bal[0] + bal[1]`) stays opaque: the integer model (D-M14, ob_fits)
  needs a bound on each read; the tests read one cell.

Business (biz repo, branch rux-proof-b3 in /home/nhanjs/projects/biz-wt/rux-proof-b3, commit 65fc41d; no remote):
- B4 (REQ-002, n accounts, D-B11): src/ok_ledger_n4 to ok_ledger_n10 (exit 0) and bad_ledger_n4 to bad_ledger_n10 (exit 63:
  the post loses one unit, the ensures fails). A runtime contract, not a proof: the evidence row says runtime-checked.
- B6 (REQ-002 per currency, D-B11): src/ok_two_ccy (exit 0), bad_two_ccy_leak (exit 63), bad_two_ccy_cross (exit 63: a
  cross-currency post fails its requires).
- spec/evidence.md: the REQ-002 row names these and the open proof; a section "Decisions of run 23" (D-B11).
- Gates: check.sh 24 pass / 0 fail; check_proof.sh (biz, ok_post/bad_post) 2 / 0; check_assumptions ok; tests/assumptions 2 / 0.

OPEN: the proof of ok_ledger_n (n = 4 to 10, the symbolic indices a and b of a transfer). Facts found in run 23 (corrected
from the first reading): the kernel DOES take cells with a linear index (cell_link: `cell $1 bal 0 1*i#0`), so a read at a
symbolic index is a cell atom. What is missing:
(a) A read at a symbolic index at the function start (no store yet) must be linked to the constant cells of the sum
    (rapp uses constant cells). R14 cannot link two cells without a store. Option: a virtual store at the base version
    (record (REG, V_pre, V0, a, C_a) with C_a the symbolic cell itself: an identity; R14 CASE 2 then gives cell_V0[K] = C_a
    under a = K). Trust: the same as a store line (the identity writes the read's own value). To be reviewed.
(b) The ensures needs the frames of every constant cell against the symbolic store indices. The case facts must be hyps of
    the obligation that uses them (D-P51), and R5 children may add only their LIN. So the ensures is split into one leaf per
    exact value of each index (a = K0 and b = K1), with the derived case facts pushed as guard hyps of the leaf (true in the
    leaf, not checked by the kernel, as the guards of the program path). Leaves: n^2, each with about 4n frame obligations.
(c) Count: about 4n^3 + 2n^2 obligations for n = 10 (about 4400, estimate, not measured). The kernel limit is 4096 obligations
    (rux/proof/README.md, Limits). Raising the limit is a constant change (no line of the cap), but it is a resource
    decision.
(d) The generator would gain about 200 lines more: 257 + 200 is over the brief's 500-line stop rule only if the estimate is
    too low. Decision needed: (i) the limit (4096 to about 6000), (ii) the leaf design of (b) against the brief's split of k
    against S (R5 binary splits), (iii) whether the stop rule of 500 lines applies to the generator as a whole.
Until then the gate ok_ledger_n is not met: no ledger program is in rux/tests/proof, and biz B4 and B6 have no proof.

Gates (measured at the end of run 23, tree 96d21d2, bootstrap first: stage 2 == stage 3, asm 391009, vfy 506997, x64 318470):
check_proof 202 pass / 0 fail (197 minimum); check_rux 240 pass / 0; check_vfy corpus 217 same / 0 diff (source-only 84),
mutants 684 same / 0 diff, rux mutants 4 same / 0 diff; check_x64 291 same, fixpoint ok (318470); check_cli 115 same / 15
unsupported; check_summary 1069 same / 140 unsupported; check_bench 83 same / 11 unsupported; tier0 30 same / 0; tier0_f64 20
same / 0.

Next run (the decisions of section 31 (d) first): the leaf split of (b) with the virtual base store of (a); then the ledger
programs ok_ledger_n for n = 4 to 10 and the mutant with the same atom before and after the write.

## 32. Status after run 24 (brief-unified-11, ok_ledger_n; start commit 80ca3fc; NO code change, the gate stays OPEN)

Result in one line: the lead's decisions (1) to (4) cannot close the gate as written. The blocker is in the kernel rule R5
(ob::r5), not in the size of the work: a leaf of the split by exact values cannot carry its cell facts. No code is changed,
no test is added, nothing is pushed (the gate is not green). The blocker needs a TCB decision from the lead (D-P53).

Decisions of the lead, status:
- (1) MAXOB 4096 -> 8192: NOT applied. Alone it changes no gated result. It also needs the derived constants MAXLIN and
  MAXCOEF (both 4096 * 66 = 270336, literal) and the region sizes r_ob (98304), r_lin (811008), r_coef (270336) and r_term
  (2097152) that follow from them. Estimate of the ledger: about 4n^3 + 2n^2 obligations (about 4400 for n = 10, not measured).
- (2) virtual store at the base version: NOT built. It needs a link between a cell at a symbolic index and a cell at a constant
  index (see (b) below), which no rule has.
- (3) generator up to 700 new lines for this part: not used (0 lines written).
- (4) split by exact values of a and b (n^2 leaves): NOT built. The leaves are the blocker below.

D-P53 (found in run 24, OPEN; needs the lead's decision). A case split needs its leaves to carry the cell facts of the
case. Three facts about the kernel make this impossible as the design stands:
(a) ob::r5: a child's hyps are its parent's hyps or its own LIN (and -LIN-1 in the second child). So a leaf of an R5 tree
    cannot get a cell hyp (tag 5) that is not in the root. A cell fact of the frame of R[k] for a store at a symbolic index a
    holds only under the case (k < a, or k > a, or k = a). It is not in the root, so it is not in any leaf.
    The frame in each branch needs R14 with its case fact, and the R14 obligation is not an R5 child.
(b) ob::r14 (CASE 2 and CASE 0/1) requires the index forms of OLD and NEW to be the same linear form (lineq). The base read
    bal[a] (a symbolic cell C_a at the start version) and the constant cell bal[K] of the requires (the sum rapp) therefore have
    no link, even under a = K. The virtual store of decision (2) is also a store with index a, so it does not help.
(c) Under a = K the case facts of the frames are the literal forms a - k - 1 >= 0 (k < K, CASE 0), k - a - 1 >= 0 (CASE 1) and
    both k - a >= 0 and a - k >= 0 (CASE 2). R5 on the atoms a - k - 1 and a - k gives exactly these as LIN, so the case facts
    are reachable as LIN. What is missing is only (a).

The two rule changes that would close it (not applied; both are TCB changes; the lead decides):
- Option A (0 new lines in oblig.rux; a condition in ob::r5): a child of R5 may also have a hyp tagged cell (r_htag = 5) that is
  not in the parent. No new trust: check_all already runs ob::cells_backed on every obligation (the cell hyp needs an accepted R14
  earlier with that goal AND its case fact as a hyp of the child, D-P51). The rule text (README, R5) changes; a test with a
  cell fact in a child and a mutant with the case fact removed are needed.
- Option B (about 8 to 12 new lines in ob::r14): CASE 2 accepts OLD and NEW whose index forms differ, when their difference
  is zero by the two hyps of the case (a - k >= 0 and k - a >= 0 both present). Kernel 3996 -> about 4005 to 4010: OVER the cap
  of 4000 (D-P50). Either the cap is raised again (lead's decision (1) style) or the option is not taken.
Without A and B the ledger gate has no proof, and B4 and B6 stay runtime-checked. With A and B the leaves are n^2 with about 4n
frame obligations each (estimate, not built). Option A alone does not close (b).

Business (biz repo, branch rux-proof-b3, commit 65fc41d, unchanged): B4 (REQ-002, n = 4 to 10) and B6 (REQ-002 per currency) are
runtime contracts only. No proof claim is made.

Gates (measured in run 24 on 80ca3fc, the tree of run 23 with no code change; bootstrap first):
- bootstrap: ok, asm 391009, vfy 506997, x64 318470 bytes, stage 2 == stage 3.
- check_proof: 202 pass / 0 fail (minimum 197). check_rux: 240 pass / 0. check_vfy: corpus 217 same / 0 diff (source-only 84),
  mutants 684 same / 0 diff, rux mutants 4 same / 0 diff. check_x64: 291 same, fixpoint ok (318470). check_cli: 115 same / 15
  unsupported. check_summary: 1069 same / 140 unsupported (it prints one stderr line, a missing packages/ws_frame/ws_frame.rul;
  its exit is 0, the same as before). check_bench: 83 same / 11 unsupported. tier0: 30 same / 0. tier0_f64: 20 same / 0.
- biz (rux-proof-b3, 65fc41d): check.sh 24 pass / 0 fail, check_proof.sh 2 pass / 0 fail, check_assumptions ok (24 certificates,
  3 requirements). The biz scripts find rux, rulc and the kernel only through RUX, RULC and OBLIG; their defaults point at a
  job directory that does not exist any more, so the run used the binaries of rux/build of this worktree.

Next run (the lead decides first):
(i) approve or refuse Option A (D-P53) and Option B (cap 4000 -> about 4010, or leave the gate open);
(ii) with A (and B if approved): the leaf generator for ok_ledger_n (n = 4 to 10): the split of a and b into exact values by
     R5 (atoms a - k - 1 and a - k), the frames per leaf, the base link of (b), and MAXOB 8192 with MAXLIN and MAXCOEF.

## 33. Status after run 25 (brief-unified-11, ok_ledger_n; start commit b267eba; commit f5e73c8 = D-P53 option A)

Result in one line: D-P53 is decided and built (option A, the R5 child may hold a cell hyp; the cell link is checked by
cells_backed as for every obligation). The gate ok_ledger_n is still OPEN: running the generator on its sources shows three
more language blockers (below) that the run 24 plan did not cover. No generator line is written, MAXOB is not raised.

Decisions of the lead (run 25):
- D-P53 option A: DONE (f5e73c8). ob::r5: a hyp of B1 or B2 tagged cell (r_htag = 5) may be absent from the parent. TCB: no new
  trust; cells_backed (D-P51) checks the cell hyp in the child with its R14 and that R14's case fact (hyps of the child, not of
  the parent, ob::hyp_is(b, ...)). Kernel 3996 -> 3997 lines (one comment line); cap 4000 (D-P50) kept.
  Tests: accept/cell_child (proved 4; the old kernel refuses it at the R5 obligation, measured); mutants/cell_child_nor14 (the
  child uses a cell that no R14 proves) and mutants/cell_child_nocase (the R14 case fact is missing from the child); both
  refused with the .err text. The README R5 bullet is updated.
- Option B (cap 4000 -> about 4010): NOT taken (lead's decision). The cap is unchanged.
- (1) MAXOB 4096 -> 8192: NOT applied. No obligation is generated for ok_ledger_n yet, so nothing exceeds 4096.
- (2) virtual store at the base version: NOT built (link (b) of run 24 still open, see below).
- (3) generator 700 new lines: 0 lines written. Stop rule not reached (the blockers below come first).
- (4) split by exact values of a and b: NOT built.

Blockers found in run 25 (each checked by running rux/build/rux --oblig; biz sources at 65fc41d are unchanged):
(a) `loop` in a pure fn is refused: "the proof slice does not support this statement `loop`" (loopsum test; the sources
    ok_ledger_n*.rux have `total()` with `loop @bound(n)`). A sum over a region is only the recursive spec form of D-P52
    (`if n == 0 { return 0 }` then `return f(n - 1) + R[n - 1]`), so the sources must change shape (a business source edit).
(b) A contract may not index a region: `requires amt <= bal[src]` is refused ("a contract may not index a region", ledger test
    at line 24). The sources read the balance through `bal_of(src)`, which the proof slice does not take either ("index and
    calls are not supported in a contract of the proof slice `bal_of`").
(c) A spec fn reads a region only at a constant argument (K_RAPP_ARG, D-P52). `spec fn cell(a) { return bal[a] }` is refused
    with the spec shape message (symread test). So the symbolic read a of the transfer has no spec form at all.
(d) The frame of a sum (rapp) under a store at a symbolic index: no rule and no generator code (the split of k against S).
(e) Link (b) of run 24 (bal[a] at a symbolic a and bal[K] of the sum under a = K): unchanged. Option A does not close it.
    It needs Option B (cap, lead's decision) or leaves that are generated with the index substituted by the constant K (a new
    trust: the generator would state the specialization, which the kernel does not check). A TCB decision for the lead.
Estimate (not measured, unchanged): about 4n^3 + 2n^2 obligations, about 4400 at n = 10 (above 4096: MAXOB must be raised with
its derived constants when the generator writes them).

Business (biz, branch rux-proof-b3, commit 65fc41d, no remote, unchanged): B4 (n = 4 to 10) and B6 stay runtime contracts. The
biz gates pass with the new kernel: check.sh 24 pass / 0 fail; check_proof.sh 2 pass / 0 fail; check_assumptions ok (24
certificates, 3 requirements). The biz scripts were run with RUX and RULC from rux/build of this worktree and OBLIG = the
kernel built from f5e73c8.

Gates (measured on f5e73c8, bootstrap first; the Rux binaries are unchanged by the kernel change, the sizes are the same):
- bootstrap: ok, asm 391009, vfy 506997, x64 318470 bytes, stage 2 == stage 3.
- check_proof: 205 pass / 0 fail (was 202; +3: accept/cell_child, mutants/cell_child_nor14, mutants/cell_child_nocase). Minimum 202.
- check_rux 240 pass / 0. check_vfy: corpus 217 same / 0 diff (source-only 84), mutants 684 same / 0 diff, rux mutants 4 same / 0 diff.
- check_x64: 291 same, fixpoint ok (318470 bytes). check_cli: 115 same / 15 unsupported. check_summary: 1069 same / 140
  unsupported (the same stderr line about packages/ws_frame/ws_frame.rul as before; exit 0). check_bench: 83 same / 11 unsupported.
- tier0: 30 same / 0 different. tier0_f64: 20 same / 0 different.

Next run (the lead decides first):
(i) approve a source change of the ok_ledger_n sites (a: total() as the recursive spec form; b: the requires in the recursive or
    constant form) or a language extension for symbolic region reads in contracts and spec fns (blockers (a) to (c));
(ii) decide link (b): Option B (cap 4000 -> about 4010) or specialization leaves (a new TCB trust);
(iii) then the sum frame under a symbolic store (d), the generator for the split of a and b, and MAXOB 8192 with MAXLIN and
     MAXCOEF (the derived constants of run 24).

## 34. Status after run 26 (brief-unified-11, ok_ledger_n, continued; start commit 72a3c35; D-P54 2a8e398, D-P55 aa0c49d)

Result in one line: the frame of a read under a store at a symbolic index works (D-P54 contracts, D-P55 split on the index
against the store index), with the kernel unchanged (3997 lines, cap 4000). The ok_ledger_n gate is still OPEN: the sources
need the remaining steps below, measured this run.

Decisions (run 26):
- D-P54 (done in 2a8e398): region reads in requires and ensures at a symbolic index (the cell of the state at entry; the
  base cell links to the stores by R14). TCB: none new (the kernel's R14 and R1 check each link). Kernel unchanged.
- D-P55 (done in aa0c49d): an ensures read after a store at a symbolic index is split by R5 on K-S (children K-S >= 0 and
  -(K-S)-1 >= 0, exhaustive over the integers). The parent's window is its entry window. The case fact of R14 is the
  window fact of its child (rf_eq_fact compares linear forms term by term, order-independent). TCB: none new (R5 and R14
  exist). Kernel unchanged. Generator for D-P54+D-P55: +242/-41 lines against 2a8e398 (under the 700 stop rule).
- MAXOB: not changed (no ok_ledger_n obligation count is measured yet; see the blockers).
- Cap D-P50 (kernel <= 4000): 3997 lines, not exceeded.

Bugs found and fixed in run 26 (each one made a sound refusal or an unsound silence; now refused or proved as is right):
- a walk that reached a version with no store returned -1 (opaque) instead of the cell: now the cell of the current version.
- R14 facts of the second case got tag 5 (cell) instead of 3 (guard): the tag is restored after each fact.
- a goal-less atom (all its facts are cell facts) was accepted silently: now refused (K_OB_E14).
- the R5 parent emitted with the window of child B (its fact -LIN-1 and cell facts): now the entry window.
- the equality of linear forms compared terms by position: now by name.

Gate (measured on aa0c49d, bootstrap first, all from $CLAUDE_JOB_DIR logs of this run):
- bootstrap: ok, asm 391009, vfy 506997, x64 318470 bytes, stage 2 == stage 3.
- check_proof 215 pass / 0 fail (was 205 at f5e73c8; 213 at 2a8e398; +2 new: ok_split_frame, bad_split_frame). Minimum 202.
  Golden updates, made in this run for the tests of D-P54: ok_frame_req.out (proved 11 -> 13: the read of a call-site cell
  is now the current cell) and bad_frame_req.err (the refusal is now the ensures refusal, the right one).
- check_rux 240 / 0. check_vfy: corpus 217 same / 0 diff (source-only 84), mutants 684 same / 0 diff, rux mutants 4 same / 0 diff.
- check_x64: 291 same, fixpoint ok (318470 bytes). check_cli 115 same / 0 diff / 15 unsupported. check_summary 1069 same / 0 diff
  / 140 unsupported (the same missing packages/stdlib stderr lines as before; exit 0). check_bench 83 same / 0 diff / 11
  unsupported. tier0 30 same / 0 diff. tier0_f64 20 same / 0 diff.
- biz (branch rux-proof-b3, 65fc41d, local only, unchanged): check.sh 24 / 0; check_proof 2 / 0; check_assumptions ok (24
  certificates, 3 requirements). Run with RUX and RULC of rux/build and OBLIG = the kernel of this worktree.

Business, measured (the lead's items 1 to 3; the biz sources are NOT changed in the repo this run):
- The loop in pure fn total() is refused (blocker a): the source must change. A recursive region spec (D-P52) with a constant
  argument works in a contract: the copy ok_ledger_n4 with `spec fn total(n)` and `total(4) == snap[0]` gives obligations.
- A spec fn cannot be called in a body or in main (K_SPEC_E2): the runtime sum needs a separate fn with no spec call, and its
  link to the spec sum (call ensures instantiation, gap (c) of run 25) is not built. So the body sums are written out.
- `spec fn snap_val() { return snap[0] }` is refused by the region spec form (D-P52 allows the recursive form only): the
  source reads snap[0] in the contract directly.
- With those edits (scratch copy, not committed) the generator writes 70 obligations and the kernel refuses 3:
  (1) ensures total(4) == snap[0] at the return of post: the sum must be framed under three symbolic stores (src, dst, 3):
      the frame of a sum under a store at a symbolic index (d of run 25) is still not built (the split is for a read only);
  (2) call to post: amt <= bal[src] after `if amt > bal[src] { return 0 }`: the branch clears the cells (D-M12), so the
      guard's fact on bal[src] is lost before the call. A source change (read the balance once into a local and check
      that local) or a generator rule for the branch fact is needed.
  The bounds: ob_fits needs the balances bounded (+-2^24); no state invariant gives it. Not in the lead's plan.

Next (the lead decides):
(i) the frame of a sum under a store at a symbolic index (the sum of R15 split by the index, for the three stores of post);
(ii) the branch fact on a cell after an if (D-M12 clears it): either keep the fact for a guard on the cell's own atom, or the
     source computes the amounts before the if;
(iii) the call-ensures instantiation (result of a callee = its ensures at the call's arguments), for snap[0] = total(4);
(iv) the bounds invariant of the balances (a state invariant, D-B?) for ob_fits;
(v) MAXOB 8192 and the derived constants (MAXLIN, MAXCOEF) once the obligation count of ok_ledger_n is measured (about 4400
    at n = 10, the estimate of run 25; not measured).


## 35. Status after run 27 (brief-unified-11, ok_ledger_n, n = 4; start commit 41edd36; NO generator change kept, the gate stays OPEN)

Result in one line: the two gate items of run 27 are OPEN. The ensures total(4) == snap[0] of the n = 4 ledger is still
refused, and the frame of the sum under symbolic stores (item 2) is not built. The cause of the refusal is not the one
the brief named (see below). The experiment that made the store values linear is kept as a diff, not in the sources.

Corrections to the brief (run 27 inputs):
- There is no run 27 section in this file before this one: the last section was 34 (run 26). The commits d69795e and 41edd36
  carry D-P56 to D-P58 and D-M12 (refinement); their text is in the code comments only.
- D-P56 is taken (call-site requires, d69795e). The decision for item 2 is numbered D-P60 here; the chain selection of this
  run is D-P59 (not adopted).
- The error "exit 72" was not reproduced. No exit code 72 is defined in the generator, the kernel or this file. The
  reproducible refusal is the kernel's exit 1 (ensures may not hold, at the ensures line of the return of post).

Measured on 41edd36 (bootstrap ok, stage 2 == stage 3; check_proof 218 pass / 0 fail, 12.7 s; the baseline is the archive of
HEAD built in a clean copy):
- The n = 4 scratch program (spec fn total(n) recursive, total(4) == snap[0] in requires and ensures of post; the sum of the
  body written out in transfer; the copy is not committed, the biz source is untouched): 1041 obligations, 29851 lines; the
  kernel refuses at the ensures (exit 1). The two ensures obligations (goal total(4) - snap[0] >= 0 and <= 0) carry 24 hyps
  each and an R1 certificate that is printed as zeros (no certificate found). The goal has 25 rows (> 14, the mask search
  limit): ob_lp is tried and gives nothing.
- Why the sum cannot be framed (cause, measured by probes; not the fact cut the brief assumed): the store values are opaque
  symbols. ob_arith (D-M14) makes bal[src] - amt opaque when a bound of bal[src] is not provable from the facts in scope.
  Bounds on the entry cells can be written as requires (|bal[i]| <= 10^6 for each constant index and for bal[src], bal[dst];
  the literal 16777216 is not a constant of ob_expr, which takes v < 2^24: use a smaller bound). With them, a store
  `bal[src] = bal[src] - amt` is linear, but `bal[dst] = bal[dst] + amt - fee` after it stays opaque: the bound of the
  cell at version 1 needs the R14 link, which the bound check does not use. Reading the values into locals first
  (`let b = bal[dst]`) makes the store linear only when the bound chain is selected: b = cell (an equality), the cell bounds
  (pass 2), and for fee the chain fee >= 0 with fee <= amt <= 10^6 (two inequalities, pass 2 of the relation).
- Selection (ob_select_np, D-P58): for a bound np = 1, so the cell bounds of a 2-hop chain are not reached (the probe with
  let a and let b, and the store at dst only, shows the same). With np = 3 the chain is reached, but the selected set then
  has more than 13 rows and the mask search is skipped; the LP does not find a certificate on that set. The selection
  cap (OB_SEL_MAX 24 -> 32) changes nothing: the count of selected facts is set by the relation, not by the cap.
- A debug build (failt messages as flags, removed after use) showed: the failing check is the upper bound of b + amt,
  the selected set holds the dst cell bound, and its size is above 13 (the LP path).

Experiment D-P59 (chain selection as fallback, generator only, kernel unchanged; kept as doc/design/rux-proof-run27-d59-selection.diff,
not applied):
- ob_select_np tries, when the default selection has no certificate (checked by ob_cert), a chain selection (3 passes; an
  equality marks its symbols, an inequality does not), then the default with 3 passes, and keeps the default when all fail
  (the output of the failing case is unchanged). Candidates are checked with the 0/1 mask search only, at most 13 rows
  (cheap mode, no 3^12, 17^4 or LP pass). Candidates run only for bound checks (ob_fits and ob_bound_emit, the same
  decision in both). ob_cert has a memo keyed by (goal, window, count, facts, selection id).
- Result: check_proof 218 pass / 0 fail with the goldens unchanged (no existing .oblig or .out is edited). The n = 4 body
  with the locals gets linear store values (1061 obligations); the ensures is still refused (item 2 is missing).
  Cost: check_proof 35 s against 12.7 s (the fib tests bad_fib_nouse 0.25 s -> 13 s: the failing bound checks of a fib
  program run the candidates). The 10-row cheap limit makes the n = 4 stores opaque again; 13 rows restores them.
  A probe with twelve duplicate requires of fee (more than 13 facts share a symbol) refuses the chain again: the
  fallback is fragile, not a rule.
- The check of the cheap mode and the memo was done on bisected builds (the ob_cert memo is neutral in time; the
  candidates account for the whole cost). Not adopted: no gate item is reached, and the cost is 2.8 times on check_proof.

Item 2 (the frame of the sum under symbolic stores), not built. Proposal D-P60 (for the next run):
- The sum over the region at a version is the spec sum (R15, the rapp atoms). A store at a symbolic index S from version v
  to v + 1 changes exactly one cell: the frame needs one R14 per cell and per direction (4 cells, 2 directions, 3 stores:
  24 links), each with its case fact as a hyp (D-P51). That is linear in the stores, not a product, provided each R14 is
  one obligation (the case split of R5 is not used here). The sum then needs one certificate over those 24 links and the
  store values: 25 to 30 rows, above the mask limit (LP only).
- Fixed split: split by the index of the first store only (the three stores of post are src, dst, 3; the constant 3 needs
  no split), giving at most 2 x 2 children (src vs 0..3 is decided by the requires src < 4 and src != 3, dst the same).
  This is the "3 stores fixed" option of the brief; the product over all stores is 2^(cells x stores) and is not built.
- TCB: none new (R14 and R1 exist). Kernel unchanged (3997 lines, cap 4000 D-P50 kept). Generator: not estimated (the
  selection of 25 to 30 rows needs an LP that accepts them; measure first).

Business and recommendation (the lead decides):
- B4 (n = 4 accounts, symbolic src and dst) needs three generator items: the bound chain of the stores (D-P59, costly as
  measured, or a state invariant of the balances, which is a source change in biz), the sum frame under symbolic stores
  (D-P60, not built), and the call-ensures instantiation (snap[0] = total(4) at the call of post). Each is one or more
  runs, and the check cost of the proof gate grows with each.
- Recommendation: narrow B4 and B6 to constant-index stores for the next run (a transfer between constant accounts, or
  the source keeps the sum over locals), and keep ok_ledger_n (symbolic index) as its own item under D-P60. Continue B4
  only after the bounds invariant (iv) is decided: it removes the chain problem at its root.
- The mutant of item 1 (bal[1] = bal[1] + amt + 1) was not run: the ensures it targets is not accepted yet.

## 36. Status after run 28 (memsafe-complete.md, L2 items 1 to 4; start commit 5c20db4; commits 84c144a, a8681d9, 60a2dd8, 04b280d, db70964)

Generator only. `rux/proof/oblig.rux` is unchanged (3997 lines, cap 4000, D-P50).

Measured on the same 198 region files (rux --oblig, then the kernel):

| After | Accepted | Refused | Outside the fragment |
|---|---|---|---|
| start (5c20db4) | 43 | 29 | 126 |
| L2.2 masks and shifts | 45 | 27 | 126 |
| L2.3 counter invariant | 46 | 26 | 126 |
| L2.1 lengths as values | 56 | 39 | 103 |
| L2.4 calls over 4 arguments | 73 | 39 | 86 |

No file accepted at the start is refused or outside at the end. "Fixed length" refusals 50 -> 0; "more than 4
arguments" 13 -> 0. 13 files that were outside are now refused: 10 read the input region without a length test and
trap 71 on empty input (run), 3 are safe but need a written fact (RUL50-26: `len(buf) == i` across `grow`;
regmove.rux and sys.rux: a requires).

Decisions and TCB:

- D-P61 (L2.2). `x & m` (literal m >= 0): fresh atom in [0, m]. `x << k`: `x * 2^k`. `x >>s k`: `x = 2^k q + r`.
  `x >> k`: the same, only when the generator proves `x >= 0` (then also a kind 10 obligation). TCB: +0 kernel
  lines; new generator facts (tag ssa) about `and`, `shl`, `shr`, `sar`.
- D-P62 (L2.3). The generator writes the invariant `i >= c0` of a simple counter with its obligations (kinds 3, 4).
  TCB: none: the kernel checks them.
- D-P63 (L2.1). A variable length is a symbol with `0 <= len <= max`, and `len >= min` unless a move or a receive
  can set it; `new`, `grow`, `free`, `drop` set it; a program scan says which regions can change. TCB: +0 kernel
  lines; new generator facts about the run-time behaviour of region lengths (x64 region init, RegionNew, RegionGrow,
  RegionFree, RegionMove, channel receive) and trust in that scan (a builtin missing from `ob_resize_name` would be
  unsound). A `new`, `grow`, `free` or `drop` inside a larger expression only forgets the length.
- D-P64 (soundness fix, found in this run). `&&` and `||` do not short circuit, but the right operand's obligations
  used the facts of the left one: `if i < 16 && a[i] > 0` with i = 100 was proved and trapped 71. TCB: removes a
  false trust.
- L2.4. A program function takes at most 4 parameters, so the gate of the plan ("a 5-argument call with a requires")
  cannot be written. Calls with more arguments are builtins and externs; all arguments are evaluated.
- A generator fix on the way: a bound obligation of a form like `n - 1` had the constant 2^24 + 1, which the kernel
  refuses; it is lowered to 2^24 (a stronger goal).

Open, found in this run, not fixed: an index inside a contract has no bounds obligation
(`requires a[i] == a[i]`, i = 100: accepted, traps 71). See `rux-semantics-l0.md` section 8 (H1 to H3).

L0: design written (`rux-semantics-l0.md`), no Lean code.

## 37. H1: an index inside a contract (start commit dc6bfca)

A contract runs (D-M16), so `R[e]` in a `requires`, an `ensures`, an `invariant` or the bound of a `forall` is a real
access. Before this run it had no obligation: `requires a[i] == a[i]` with `i = 100` was accepted and trapped 71.

- D-P65. The generator writes the two bounds obligations (kind 1, and the overflow obligations of the index arithmetic)
  for every index of a contract, with the body path (`ob_bounds`, integer arithmetic as in the body). Facts allowed: the
  state at that point and the parts of the contract checked before it at run time (earlier clauses, and the left side of
  a top-level `&&`). No other operator short circuits (D-P64). In an invariant they are written once, at the head of an
  arbitrary iteration (the first iteration is one of them). An `if` expression or a cross call in the bound of a `forall`
  is refused. A clause with a spec call is not executed, but gets the obligations too (stricter).
  TCB: +0 kernel lines (`oblig.rux` 3997, cap 4000, D-P50; no new rule, D-P17 not used). The generator's trusted
  "obligation list is complete" now covers contracts.

Tests: `ok_ctr_req`, `ok_ctr_inv`, `bad_ctr_{req,order,or,inv,ens,forall}.rux` (.err), `bad_ctr_ifv` (.gerr), and four
mutant generators in `check_proof.sh` (obligations off everywhere, in requires, in ensures, in invariant): each one
accepts its fixture.

The 198 region files of section 36: 73 accept, 39 refuse, 86 outside, before and after; no file changed class.

`proved N` grows for programs with an index in a contract (the assume lines do not change): `ok_cells_two_fns` 8 -> 16,
`ok_frame_req` 13 -> 21, `ok_if_else_keep` 10 -> 12, `ok_if_keep` 8 -> 10, `ok_req_index` 8 -> 12, `ok_same_index`
8 -> 14, `ok_split_frame` 26 -> 36.


## 38. H3: ranges of syscalls and FFI buffers (start commit 5ff9087)

A syscall builtin and an `ro` / `mut` / `nul` buffer take a range of a region. The runtime checks it (trap 71), and
before this run it had no obligation: `sys_write(1, buf, 0, 100)` on 64 bytes was accepted.

- D-P66. For every such range the generator writes three obligations (kind 16): `off >= 0`, `n >= 0` (`n >= 1` for
  `nul`), and `len(R) - off - n >= 0`. They are written after all arguments of the call, since a later argument can
  change a length. The ranges, read from `rt/sys.S` and `x64.rux`: `sys_read`, `sys_write`, `sys_argv`, `sys_open_at`,
  `sys_bind`, `sys_connect`, `sys_getsockname` (off, n); `sys_sendto`, `sys_recvfrom` (payload, and with 7 arguments
  the address); `sys_stat` (path, and 8 words of the result); `sys_fstat` (8 words); `sys_accept` with 4 arguments
  (28 bytes); `sys_epoll_wait` (2 n words; stricter than the runtime for n > 1024, which returns an error without an
  access); every `ro` / `mut` / `nul` of an extern call.
  Two cases have no obligation: `ro(R, -1, 0)` / `mut(R, -1, 0)` (C NULL, no access), and a range with constant
  offset and length that lies inside a region of fixed length. The second is decided by the generator, unlike an array
  index, which always goes to the kernel: this keeps the `proved N` of existing outputs (`ok_ffi_six`), and is part of
  the trusted "obligation list is complete".
  TCB: +0 kernel lines (`oblig.rux` 3997, cap 4000). New trusted items: the table of ranges above and the constant case.

Tests: `ok_sys_range`, `ok_sys_var`, `ok_ffi_range`, 15 `bad_{sys,ffi}_*.rux` (.err), and seven mutant generators in
`check_proof.sh` (no range obligations; no syscall ranges; no FFI ranges; each of the three goals; a wider constant
case). Each mutant accepts its fixture.

The 198 region files of section 36: 73 accept, 39 refuse, 86 outside before; 68, 44, 86 after. 75 of the 198 call a
syscall or take an FFI buffer; 12 of them get range obligations (57 in all). Five files changed from accept to refuse:

| File | Cause | Trap 71 when run |
|---|---|---|
| `tools/bench/rul50/ref/RUL50-38.rux` | `sys_argv` result used as a length, can be negative | no argument |
| `tools/bench/rul50/ref/RUL50-39.rux` | same pattern | not run |
| `tools/bench/rul50/ref/RUL50-45.rux` | `nul(inp, 0, len(inp))`, length can be 0 | empty input |
| `rux/tests/rux/ffi_six.rux` | regions with `min 0` and no `new`: length 0 | by reading (does not load) |
| `rux/tests/rux/x64_io.rux` | `sys_read` result used as a length, can be an error | stdin closed |

Completeness gap: the generator has no fact about the result of a syscall (`sys_read` returns at most n), so a length
taken from it needs a guard.

Open: `col(R, n)` on a region (columnar `kernel fn`) is also a range with only a run-time check: `col(a, 100)` on 16
elements is accepted and traps 71. H3 is therefore closed for syscalls and FFI, not for every builtin.

## 39. D-P67: golden counts of the H1 change (user approval A)

The user approved (A) updating seven `proved N` lines after D-P65 (indexes in contracts get bounds obligations). Only the
count line changed in each file; the assume lines and verdicts are unchanged. Every added obligation is a bounds obligation
for an index that appears in a requires, ensures, invariant or forall bound, and the kernel proved each one.

| File | proved old -> new | added | reason |
|---|---|---|---|
| ok_cells_two_fns | 8 -> 16 | 8 | indexes in requires of the two functions |
| ok_frame_req | 13 -> 21 | 8 | index in requires of the frame call |
| ok_if_else_keep | 10 -> 12 | 2 | index in an ensures of the else branch |
| ok_if_keep | 8 -> 10 | 2 | index in an ensures of the then branch |
| ok_req_index | 8 -> 12 | 4 | index in requires |
| ok_same_index | 8 -> 14 | 6 | same index in requires and body |
| ok_split_frame | 26 -> 36 | 10 | indexes in contracts across split frames |

TCB: +0. The kernel is unchanged (3997 lines). Gates after the change: check_proof 273/0, check_rux 240/0, check_vfy corpus
217 same / 0 diff (mutants 684, rux mutants 4), check_x64 291 same (fixpoint ok, 318470 bytes), check_cli 115, check_summary
1069, check_bench 83. The goldens were NOT changed to make a gate pass: the verdicts were already accepted, and the only
change is the count of extra obligations the stronger check now proves.

## 40. H3: the columns of a kernel fn (start commit b9c7d5e)

`col` / `col4` / `col1` `(R [, n])` and `store_col(R [, n], v)` in a `kernel fn` access elements `0 .. n-1` of a region.
Before this run they had only the run-time check: `col(a, 100)` on 16 elements was accepted and trapped 71.

The run-time check (`cg::col_bchk`) uses the length of the FIRST column of the function for every column region. vfy
refuses columns with different length keys, and resizes, calls, branches and scalar accesses in such a function. A
`var n` that changes between two columns keeps the first value.

- D-P68. For every column the generator writes the three range obligations of kind 16 with offset 0 and the first
  column's length `n`: `0 >= 0`, `n >= 0`, `len(R) - n >= 0`. The own length of a later column is not used. A constant
  length inside a region of fixed length has no obligation (as in D-P66). When the first column is a whole region
  (`col(R)`), every later region needs `len(S) >= len(R)` (kind 16) and `len(R) >= len(S)` (kind 17).
  TCB: +0 kernel lines. New trusted item: this model of `col_bchk`.

Tests: `ok_col`, `bad_col_{len,neg,param,second}` (.err); `kern/{ok_col_req,ok_col_whole,bad_col_req,bad_col_short,
bad_col_long}` (generator and kernel only: ruxc does not build them); mutant generators `col-all`, `col-later`,
`col-equal`.

The 198 region files of section 36: 68 accept, 44 refuse, 86 outside before; 63, 49, 86 after. Five files changed from
accept to refuse: `tools/bench/rul50/ref/RUL50-40.rux`, `rux/tests/rux/{kernel_mask,kernel_mask8,kernel_region,
verr_kernel_mask1}.rux`. Each takes the column length from a parameter. These are false refusals: the four that are
meant to run are called with a length that fits (`verr_kernel_mask1` is a compile-error fixture).

Open:
- A `requires` on a columnar `kernel fn` is lowered to a branch, which vfy refuses. So a length parameter cannot be
  proved in a program that builds. Today only a constant length (inside a fixed or `min` length) and `len(R)` of the
  same region can be proved. Choices: check the `requires` of a `kernel fn` at its call sites (changes the lowering), or
  an obligation at the call sites made from the kernel fn's columns (changes the generator only).
- `col(R)` / `store_col(R, v)` without a length in a `kernel fn` trap 71 inside x64 when compiled (found here, not
  fixed, present before).

## 41. D-P69 and D-P70: decisions delegated by the user (V-1 and lengths from parameters)

D-P69 (V-1, constant index past the region size in vfy): NOT changed. The compiler already refuses it (A3, err_arr_oob),
and it is the only path that emits code. A vfy change would alter a frozen checker without adding protection on that path.
Residual risk, recorded: vfy alone accepts such an index; the compiler refuses it and the runtime check traps (exit 71).
TCB: +0. Reopen only if vfy becomes an independent gate for untrusted Rul.

D-P70 (lengths taken from a parameter or a syscall result, col and syscall ranges, D-P66 and D-P68): NOT changed in the
generator. Generating the obligation at the call site cannot help, because the length itself is unknown there. The five
refused files need the program to check its own length: a guard, or a requires on the length. Those files are bench and
test programs, not goldens; their change is a program change and is out of this decision. TCB: +0.

## 42. D-P71: overflow obligations in contracts (NOT green: 15 goldens change, waiting for a decision)

Hole (found by L1 R13, branch lean-proof 7a17202): contracts had the integer meaning with no overflow obligation, but
they run in i64. `ensures x * x >= 0` with `use sq_nonneg(x)` was `proved 1`, and `f(3037000500)` exits 63.

Decision (lead): every operation of a requires, ensures, invariant and forall bound has the body's overflow
obligation. Generator only (`ob_ctr_fit`, in the walk of D-P65): for `+ - *`, unary minus and `<<` in a contract, both
operands (the left one of `<<`) are shown within 2^24, kind 5. Unlike the body there is no opaque fallback. A forall
body is walked under `0 <= v <= HI - 1`. TCB: +0 kernel lines (3997). New trusted item: the list of operations that can
wrap (`ob_ctr_arith`).

Tests: `bad_ctr_over_{ens,req,inv,forall,hi}`, `ok_ctr_over`; mutant generators `over-all`, `over-forall`.
The 198 region files of section 36: 63 accept, 49 refuse, 86 outside before and after.

check_proof: 279 pass, 15 fail. No golden was changed.
- Accepted before, refused now (7): ok_amgm, ok_amgm_slack, ok_coef17, ok_coef5, ok_r9_window, ok_square, ok_sum_to.
- Still accepted, more obligations (2): ok_fib_use 104 -> 106, ok_select 6 -> 8.
- Still refused, extra overflow messages (6): bad_amgm_arg, bad_amgm_ineq, bad_coef17, bad_select, bad_square,
  bad_sum_to.

Open:
- A clause that calls a spec fn is ghost (D-M28): it never runs. Measured: not writing the obligations for such a
  conjunct restores ok_r9_window (proved 2) and ok_fib_use (proved 104). The decision says every operation, so this is
  not done.
- `-2^31 < x && x < 2^31` cannot be stated: a literal from 2^24 on is opaque and the kernel takes |k| <= 2^24, so such a
  requires is refused at the call site (before this change too). The body rule is |operand| <= 2^24.
- The 2^24 rule refuses products of monomials (`x * x + 2 * x` with x <= 100, ok_square): the search has no bounds for
  a monomial atom.
- Found on the way, present before: a call-site goal of a requires with a constant above 2^24 (`-16777215 <= x` with the
  argument 3) is written as is, and the kernel stops with `number out of range`.

## 43. D-P72: goldens of D-P71 updated (decision of the user)

The user approved the 15 goldens of section 42. Each new text is the current kernel output. The `.rux` sources, the
mutants of `check_proof.sh` and every other golden are unchanged. The file names stay: for the seven files that are now
refused the prefix `ok_` is history, and the `.err` file next to it states the verdict.

| file | golden | reason (overflow obligation of D-P71) |
|---|---|---|
| ok_amgm | .out -> .err | products of the unbounded a, b in the ensures |
| ok_amgm_slack | .out -> .err | products of the unbounded a, b in the ensures |
| ok_coef17 | .out -> .err | `17 * x` in the requires, x has no upper bound |
| ok_coef5 | .out -> .err | `5 * x` in the requires, x has no upper bound |
| ok_r9_window | .out -> .err | operands of `fib(n + 2) - fib(n + 1)` in the requires, n has no upper bound |
| ok_square | .out -> .err | `x * x + 2 * x` in the ensures: no bounds for a monomial atom |
| ok_sum_to | .out -> .err | `2 * s` in the invariant (line 13): s is bounded only by a later conjunct |
| ok_fib_use | .out 104 -> 106 | two more obligations, both proved |
| ok_select | .out 6 -> 8 | two more obligations, both proved |
| bad_amgm_arg | .err | refused as before, plus the overflow messages of ok_amgm |
| bad_amgm_ineq | .err | refused as before, plus the overflow messages of ok_amgm |
| bad_coef17 | .err | refused as before, plus `17 * x` |
| bad_select | .err | refused as before, plus one overflow message (line 8) |
| bad_square | .err | refused as before, plus the overflow messages of line 7 |
| bad_sum_to | .err | refused as before, plus the overflow messages of line 12 |

Open (NOT pushed because of it): three mutants of `check_proof.sh` use one of the files that are now refused and pass
when the mutant is refused. The unmodified generator is refused too, so each passes without testing its rule.

- `r13` (D-P25, ok_amgm), `relation` (D-M34, ok_r9_window), `r12-rename` (D-P22, ok_sum_to).
- Measured: the three rules still matter. Each mutant's kernel stderr has an `ensures may not hold` error that the run
  of the real generator does not have. The gate does not compare this.
- Choices: give each mutant a fixture that the real generator still proves (bounded inputs), or make the check require a
  refusal that the real generator does not give. Both change a test, so they wait for a decision.

## 44. D-P73: bounded fixtures for the three vacuous mutants of section 43

`r13`, `relation` and `r12-rename` now read `ok_amgm_bound`, `ok_r9_window_bound` and `ok_sum_to_bound`. The mutations
and the pass conditions of `check_proof.sh` are unchanged, and so are the files of section 43. TCB: +0.

The real generator proves all three. Each mutant is refused with `ensures may not hold at this return` and no other
message (measured by hand; the gate only checks that the kernel refuses).

- ok_amgm_bound: |a|, |b| <= 1000 and the squares bounded in the requires. `main` does not call `amgm`: at a call with
  constants the four goals on `a * a`, `b * b` are not proved.
- ok_r9_window_bound: n <= 30 and `fib(n + 2)`, `fib(n + 1)` bounded in the requires.
- ok_sum_to_bound: the bounds of s are stated before `2 * s` in the invariant.

## 45. D-P74: R4 refuses hyps and HI that hold an app atom of VAR (K-4)

Bug K-4 (kernel soundness). Rule R11 with a BODY of rule R4 instantiates the bounded claim at W by rewriting VAR to W in
the goal. `ob::r4` tested the hyps of the claim and `HI` only with `hasvar` (the name test). A hyp like `fib(v) - 1 >= 0`
holds the app atom `fib(v)` whose argument has VAR, and `hasvar` does not see it. The R4 claim then held only for the
hyp at VAR, but the R11 instance rewrote the goal to `fib(W)` and kept the hyp at `fib(v)`, so a false goal was proved.
The Lean model has the counterexample `r11_r4_dep_hyp_counterexample` (RulSem/Kernel/AppSub.lean) and the sound statement
`r11_app_r4_sound`, which needs `NoDep` for the hyps of the body and for `HI`.

Fix: `ob::r4` refuses a hyp of the obligation, and `HI`, when `ob::dep(_, VAR)` is 1 (an app atom or a monomial with VAR),
the same test that R3 and R3p use. Kernel size unchanged at 3975 lines. TCB: +0 (two conditions on existing tests).

Fixture: `mutants/r11_r4_app_hyp.oblig` (a hand-written certificate, as for K-1 to K-3: the generator cannot emit an R4
with such a hyp). The previous kernel printed `proved 3`; it now refuses obligations 2 and 3 (`r11_r4_app_hyp.err`).
Gate: `check_proof.sh` 305 -> 306 pass, 0 fail. No golden changed.

## 46. D-P75: vfy refuses a constant index past the region size (V-1 done, lead decision, option 1)

D-P74 was already used (section 45, K-4), so this entry is D-P75. It supersedes D-P69 (section 41), which left V-1 unchanged.

Change: `vf::ridx_proof` in `rux/vfy.rux`. When a region access has no proof of its index and the index node is a
constant, the constant must be below the region maximum length, else vfy reports
`RegionIndexOutOfBounds { slot: S, index: I, max_len: N }` (the same error family the compiler reports at A3).
TCB: +1 small check in vfy, no kernel change.

Test first: before the change `build/vfy` returned exit 0 (accept) on all three fixtures
`golden/vfy/mutants/rux/const_idx_ok.rl`, `const_idx_store.rl`, `const_idx_load.rl`. After the change the ok image is accepted
and the store and load images are refused with `RegionIndexOutOfBounds { slot: 0, index: 4, max_len: 4 }`.

Goldens that change, listed before they were changed (verdict before -> after). Reason of each: the program indexes a
region with a constant at or past its size; it exists to test the runtime trap, so refusing it in vfy is the intended result.
- corpus `rux/tests/wp-tier0/r05_bounds.rul`: accept -> refuse (`index: 2, max_len: 2`, load at index 2 of a region of 2).
- corpus `rux/wasm/tests/w2_oob.rul`: accept -> refuse (`index: 4, max_len: 4`, store at index 4 of a region of 4).
- mutant `rux/tests/wp-tier0/r05_bounds.1.rl`: accept -> refuse (`index: 2, max_len: 2`, same load, mutation keeps the index).
- mutant `rux/tests/wp-tier0/r05_bounds.2.rl`: accept -> refuse (`index: 2, max_len: 2`, same reason).
- mutant `rux/tests/wp-tier0/r04_out_region.3.rl`: accept -> refuse (`index: 65, max_len: 2`, the mutation moves the index past the region).
- mutant `rux/wasm/tests/w2_oob.2.rl`: accept -> refuse (`index: 4, max_len: 4`, same store).
- mutant `rux/wasm/tests/w4x_file.2.rl`: accept -> refuse (`index: 97, max_len: 16`, the mutation puts a constant past a 16 byte region).
- mutant `rux/wasm/tests/w2_oob.3.rl`: refuse -> refuse with another first error. It was `NonTopologicalEdge { input_node: 7 }`;
  the new check reaches the constant index at node #4 first, so the first error line is `RegionIndexOutOfBounds { slot: 0, index: 4, max_len: 4 }`.
  Not an accept to refuse change, but the golden text had to follow.
- new: `mutants-rux.txt` gets the three fixtures above (ok accept, store refuse, load refuse); `SHA256SUMS` follows the changed files.
No other golden changed.

Gates, before -> after: `check_vfy` corpus 217 same 0 diff -> 217 same 0 diff (two entries now record refusals); mutants 684 same 0 diff
-> 684 same 0 diff (seven entries now record the new verdicts); rux mutants 4 -> 7 same, 0 diff. `check_x64` fixpoint ok (318470 bytes),
291 same 0 different -> 291 same 0 different. `check_cli` 115 same, 0 different, 15 unsupported -> unchanged.
Bootstrap: stage 2 equals stage 3.

## 47. D-P77: the build tool ruxc runs the proof kernel (lead decision, option A)

D-P76 is already taken by the substitution of rule R10 in the kernel (uncommitted work of another session), so this entry is D-P77.

Problem: the kernel was a separate test step. A program whose safety depends on a `requires` (adversarial case `ok_02_param_req`: `fn f(n) requires 0 <= n && n < 8 { return tab[n] }`)
was refused by `ruxc`: the run-time check of the requires is `SysExit 63`, which needs the capability STDIO, although the kernel
proves the requires at every call site.

Design, all in the build tool (`rux/bootstrap.sh` writes `build/ruxc`), in two passes before the build:
1. Obligations and kernel. For a `.rux` program (not `--shared`): `rux NAME --oblig` writes the obligations; a `use` header is merged
   with the library certificates (`proof/merge_use.sh`, `packages/math`); `oblig` checks them. A refused obligation prints the kernel
   message and stops the build (exit 1). When the generator itself refuses, the build goes on as before (the program is outside the proof
   fragment and keeps its run-time checks), except for a program whose first line is `# proof_index`, which stops with the generator message.
2. Build. When the kernel accepted, rux runs with the new flag `--proved`: the run-time check of each `requires` is left out (the call
   sites proved it; the generator self-check D-M26 makes sure every fact of every requires has its call-site obligation). Every other check
   stays: ensures, invariants, the region bounds trap of the backend (exit 71), loop bounds, and the vfy verification.
   `--shared` builds keep all checks, since an exported function can be called by code the kernel has not seen.

`ruxc --no-kernel` skips both passes. Used by `bootstrap.sh` for the toolchain itself (the kernel does not exist yet when it starts) and by
`check_proof.sh` only for the programs that must be refused by the kernel, the generator or the merge (`.err`, `.gerr`, `.merr`), whose
expected text comes from those stages. `build/oblig` is now a bootstrap product; a missing kernel without `--no-kernel` is an error, not a skip.

Trusted base: unchanged. `vfy` and the kernel `oblig.rux` are not touched; the code added is in the untrusted generator and driver
(`rux.rux`: one flag, one skipped call; `ruxc`: the shell steps). The kernel decides acceptance; a wrong `--proved` could only remove a
requires check that the kernel has already accepted at all call sites, and vfy plus the backend trap (71) still guard every access.

Test first: `ok_02_param_req` was `REFUSED at vfy` (needs STDIO); after the change it is built and returns 0. New fixture
`tests/proof/ok_param_req.rux` (+ `.out`) does the same through `check_proof.sh`. The adversarial runner now goes through `ruxc`:
all other cases keep their verdict (those refused by vfy or trapping are now refused by ruxc earlier, still PASS).

## 48. D-P76: R10, substitution under a product (rules R2 and R12 take the substitution A := L)

The rule that memsafe-complete.md section 7 (E1) left out is now in the kernel. It is not a new rule line: R2 and R12 keep their
syntax (`rule R12 I J K BODY`), and the substitution they apply is generalised from the renaming `A := B` to `A := L`, with L any
linear form (a name, a constant, or a sum). The kernel reads the equality hyp X (hyp I, with hyp J = -X) as follows
(`ob::subst_of`): A is the first term of X with coefficient 1 and L = A - X (the other terms negated, the constant negated).
The image of a form (`ob::xadd_sig`) replaces the name A by L, and a declared monomial whose pair holds A by the product of the
images of its pair, expanded over the declared monomials (`ob::xprod`, `ob::mono_find`; an undeclared monomial refuses).
Examples: `i - 3 = 0` turns the monomial i*i into 9; `i#9 - i#3 - 1 = 0` turns i#9*i#9 into i#3*i#3 + 2*i#3 + 1. With L = B it is the old
renaming of D-M32 and D-P18, so every old certificate and mutant behaves as before.

Hypothesis of the soundness proof (Lean, `RulSem/Kernel/R10.lean`, lean-proof commit 84a90fb): as R2, the `mono` lines mean what they
say (`MonoHolds`) and BODY holds without a domain (K-3). No `NoDep` condition: an atom the substitution does not touch (an app atom with
A in its argument, a monomial without A) is kept as it is, and the valuation does not change (unlike R3 and R11). Theorems:
`r10_sound` (the R12 form: goal and hyps of BODY are images) and `r10_r2_sound` (the R2 form: hyps of BODY are images, goal as
written). Axioms: propext, Classical.choice, Quot.sound. No sorry.

Kernel size: 3975 -> 3986 lines (cap 4000). The functions `sig`, `subpair`, `sigeq`, `sigin` are replaced by `subst_of`, `fx`, `xprod`
and a shorter `xadd_sig` and `hypsin_sig` (two new r_st slots, ST_SA and ST_SL). The mutation test `nosig` of check_proof.sh follows the
function: it now forces `xadd_sig` to rewrite no monomial, and also refuses `accept/r10_const` and `accept/r10_shift`.

Producer (generator, not trusted: `ob_sq_*` in rux.rux). When an obligation has no certificate (no R1, R9 or R12), a square monomial
a*a of the goal or of the facts, with a variable a that has constant bounds lo <= a <= hi among the facts (hi - lo <= 15), gets three lemma
facts, tagged ssa: a*a >= 0 (rule R13), the secant (lo + hi)*a - lo*hi - a*a >= 0, and M - a*a >= 0 with M = max(lo*lo, hi*hi). Each
of the last two is an obligation proved by a chain of rule R5 over the cases a = hi, hi - 1, ..., lo; each case is a rule R12 (X = a - t,
the substitution a := t, rule R10) whose body is the constant (t - lo)*(hi - t) (resp. M - t*t) >= 0 by R1. R1 is then tried again. Two
related changes: `ob_fits` and the two bound obligations of `ob_bound_emit` retry with three selection passes when one pass gives no
certificate (the lemma facts are two symbols away from the operand); the new kind 18 gives the three texts of the lemma obligations.

Tests first. Before the change the kernel refused `accept/r10_const.oblig` and `accept/r10_shift.oblig` (hand-written, the cases of the
two examples above), and `rux` refused `ok_nl_sq_k` (index `k` with k == i*i in a region of 16: no certificate) and `ok_nl_sq16`
(invariant `0 <= i*i <= 4*i`: not preserved). Now accepted: `ok_nl_sq_k` (proved 47), `ok_nl_sq16` (proved 49), `accept/r10_const`,
`accept/r10_shift` (proved 2 each). Refused: mutants `r10_wrong_const`, `r10_no_decl`, `r10_no_unit`, `r10_shift_wrong` (the body is proved alone,
the image does not match), `bad_nl_oob` (the same program as ok_nl_sq_k with a region of 8: index 9 may occur, refused by the generator,
`.gerr`).

Finding that changes the brief: the program `nl_ok` as written, with the invariant `i*i <= 3*i`, is not true. At the head of the loop
the invariant is checked after `i = i + 1`: for i = 3 the next value is 4 and 4*4 = 16 > 12 = 3*4. No sound rule can prove it, and the kernel
refuses obligation 26 of that program (`-2*i + 3*i' - i*i - 1 >= 0` at i = 3, i*i = 9: -4). It is kept as `bad_nl_inv_false` (refused by
the kernel, `.err`). The same program with the true invariant `i*i <= 4*i` (true at i = 4, preserved: (i+1)^2 <= 4(i+1) for i <= 3) is
`ok_nl_sq16`, accepted. R10 alone does not make `ok_nl_sq_k` or `ok_nl_sq16` provable: the facts about i*i in the loop need the bounds
of the square that the producer above derives by cases, and the substitution under a product is what proves each case.

Gates, before -> after: `check_proof.sh` 306 pass, 0 fail -> 316 pass, 0 fail (new: 4 fixtures, 2 accept, 4 mutants; no golden changed).
`check_vfy` corpus 217 same, 0 diff -> 217 same, 0 diff; mutants 684 same -> 684 same; rux mutants 7 same -> 7 same. `check_rux.sh` 240 pass.
`rux` rebuilt by `ruxc rux/rux.rux` is a fixpoint (a second build is byte for byte equal). `check_rux_comments.sh` fails in the same way
before and after (one comment line of rux.rul, `fn_dense`), not caused by this change.

## 49. D-P78 to D-P84: the remaining algebraic operations

The operations of memsafe-complete.md section 3: division and remainder, bit operators and shifts, i64 wrap-around, polynomial equalities, the
ensures of a callee. No kernel rule line is added. The kernel changes are a bound on a product (K-5), the limit of terms (8 to 15) and one hyp tag
(`ens`). oblig.rux: 3986 -> 3996 lines (cap 4000).

The trust boundary is that of D-M17: the kernel checks the premise obligations and the certificate, and takes the hyps as given. Each `ssa` fact schema
of the generator below is a Lean theorem over the L0 operators (`lean-proof/RulSem/OpFacts.lean`). That the generator writes the premises
is tested, not proved: mutants `op-unchecked` and `op-premises` of check_proof.sh, and the random test described under "Evidence".

- D-P78. Division, remainder, bit operators and shifts are facts of the generator, not kernel rules.
  Reason: the facts are linear in the operands and in one atom for the result, so R1 uses them as they are, and the kernel has 4 free lines.
  Other choice: a rule per operator in the kernel. It does not fit in the cap; raising the cap makes the trusted part larger for facts that Lean already
  proves once. Example: `tab[x % n]` with 0 <= x, 1 <= n <= 16 needs the two facts r >= 0 and n - 1 - r >= 0 and two obligations (x >= 0, n - 1 >= 0).
  Facts (each line: premise, checked by the kernel => fact):
  - `x / d`, `x % d`, literal d >= 1: x = d*q + r, |r| <= d - 1, for every x; x >= 0 => r >= 0, q >= 0.
  - `x / y`, `x % y`: x = y*q + r (a monomial); x >= 0 => 0 <= r <= x, -x <= q <= x; y >= 1 => |r| <= y - 1; both => q >= 0; |x| <= 2^24 => |q|, |r| <= 2^24.
  - a form whose coefficients are all divisible by d, or two constants: the exact result.
  - `x & y`: y >= 0 => 0 <= r <= y (and the same for x). `x | y`: both >= 0 => r >= x, r >= y, r <= x + y. `x ^ y`: both >= 0 => 0 <= r <= x + y.
    Both <= 2^k - 1 => r <= 2^k - 1 for `|` and `^`.
  - `x << y`: 0 <= x <= 2^24, 0 <= y <= K <= 24 => x <= r <= 2^K * x; `1 << y` >= y + 1.
  - `x >> y`: x >= 0 => 0 <= r <= x for every count; a literal count n >= 1 => r >= 0, and n >= 40 => r <= 2^(64-n) - 1, for every x.
    `x >>s n`: x = 2^n * q + r, 0 <= r <= 2^n - 1, for every x.
  - The same operator on the same operands is one atom, so `ensures result == x % n` meets the `x % n` of the body.
- D-P78a. A dividend that may be negative is not an error any more. Until now `x % 16` of such an x was refused (kind 10). Other choice: keep the refusal.
  Example: `let r = x % 16  if r < 0 { return tab[r + 16] }  return tab[r]` is safe and was refused (`ok_div_neg`). `tab[x % 16]` alone is still
  refused, at the index (`bad_div_neg`: x = -1 gives -1). The text of `bad_divmod_sign` changes for this reason; it is still refused.
- D-P78b. No obligation that a divisor is not zero. Division by zero stops the program with trap 72 and reads no memory, so it is outside the claim
  (memory safety). Other choice: an obligation. Then `total / n` in a program that never checks n stops building although it cannot touch memory.
- D-P78c (K-5, kernel fault, fixed). `ob::xprod` multiplied three integers of the file, up to 2^72, in i64. `-65536 * 2^24 * 2^24` wrapped to 0
  and the kernel accepted `-65536 * (i*i) >= 0`, which is false (`mutants/r12_wrap`, accepted before: `proved 2`). A partial product above 2^28 is
  now refused, so every sum stays below 2^63 (Lean `xprod_fits`). Other choice: a smaller limit for all integers of the IR (2^20). Then the bound
  2^24 of the operands (D-M14) is no longer printable and every arithmetic obligation is lost. Mutant `r12-wrap`: without the bound the kernel accepts it.
- D-P79. An operation does not wrap when its integer result lies between two values of the program. D-M14 asks |operand| <= 2^24, so `i + 1` with
  i < n and no bound of n was opaque. Now, in this order: both operands within 2^24 (as before); both operands with a known power-of-two size,
  sum at most 2^62 (`a*b + c` with a, b, c <= 100000); a difference of two values >= 0; lo <= result <= hi with lo and hi each a constant or a
  64-bit value in scope (`i <= i + 1 <= n`). The bounds are obligations. Otherwise the result is opaque: no fact, always sound.
  Other choice: take the integer fact without a proof. Example: `if i + 1 < 16 { tab[i] }` with i = 2^63 - 1: i + 1 is -2^63, the guard holds and the index
  is out of range (`bad_wrap_guard`, trap 71 at run time). Another choice: model `mod 2^64` in the kernel. Then every sum needs a case split
  on the wrap, and `x + 1 > x` stays unprovable, which is right, for a much larger kernel. The quotient of `x / y` is not used as hi or lo: MIN / -1 is 2^63.
- D-P79a. Contracts use the same size rule. `ensures result == x*x + 2*x + 1` with x <= 100 was refused because no fact bounds x*x by 2^24, although it
  cannot wrap: `ok_square` is now proved (its `.err` is gone). The `bad_ctr_over_*` programs are still refused.
- D-P80 (generator fault, fixed). A comparison of `f64` gives no fact. The generator took `a < n` false as `a >= n`; with n = NaN every comparison
  is false, the facts contradict each other and any index was accepted (`bad_float_guard`: was `proved 2`, trap 71 at run time). The lowering now records the
  type of each operator. Other choice: only `<` true gives a fact, `<` false none. Sound, but rounding still makes `x + 1.0 > x` false for large x.
- D-P81 (generator fault, fixed). Every conjunct of a requires has an obligation at the call. `a != 0`, `a == 1 || a == 2`, a `bool` and a comparison of
  `f64` gave none, and an accepted program has no run-time check of its requires: `f(0)` ran with `requires a != 0` (`bad_req_ne`, `bad_req_or`: was
  `proved 0`). Now `!=` is proved on one side, `||` by one disjunct or by the split of `ob_ens_or`; for a `bool` or an `f64` the generator
  refuses, so the program keeps its run-time checks. Other choice: assume them with a tag. Then the caller breaks the contract and nothing reports it.
  A guard or a contract `a != b` with a >= b known gives a >= b + 1 (`n != 0` and n >= 0 give n >= 1).
- D-P82. Polynomial equalities. (1) R12 takes any equality hyp A = L from the generator, not only A = B: after `while i < 10` with i <= 10 the goal
  i*i == 100 becomes 100 == 100 (`ok_pin_exit`, `ok_pin_big`), and i + 1 = n gives (n-1)*(n-1) (`ok_pin_shift`). The kernel had this rule (D-P76).
  (2) At most 15 terms in a form, not 8: `(a+b+c+1)*(a+b+c+1)` has 10 (`ok_many_terms`). 15 and not 16: a certificate of R9 has up to 69 forms and
  the accumulator TOUCHN is 2048 names (it was 1024); 64 terms would need 69 * 64 = 4416 names and the kernel would stop with trap 71 on a valid file.
  (3) The simplex gives up when an entry passes 2^31. It now tries again with the constants divided by 2^6 and 2^12, rounded to the safe side; the integers
  found are checked exactly by the generator and by the kernel. Other choice: 128-bit entries. Slower, and not needed for the case that is open:
  sum_to with n <= 1000 is proved (`ok_sum_thousand`, was refused). The invariant writes the bound of s before `2 * s`: contract checks run left to right
  (D-P65), so `pending/ok_sum_to.rux`, which writes it after, is still refused; the messages name the multiplication and the invariant.
  (4) Before the search of small coefficients the simplex decides that no certificate exists. The certificates found are the same, byte for byte.
- D-P83. After a call the ensures of the callee are hyps with the tag `ens`, with result := the returned value and the parameters := the arguments
  (D-M20 closed). They are proved at each return of the callee, and their run-time checks stay. The kernel lists them (`assume ens ...`).
  A clause that names a parameter the callee assigns is skipped: `fn step(n) ensures result > n { n = 0  return 1 }` is proved for the last value of n, and
  step(20) returns 1 (`bad_ens_param`; mutant `op-ensparam` accepts a wrong index). A clause that reads a region or a length is skipped.
  Other choice: refuse a function that assigns a parameter named in its ensures. That stops programs that build today. A tag of its own and not `ssa`:
  with `ssa` the list of assumptions of a proved program would not show that it rests on the ensures of another function.
- D-P84. Expected outputs changed: 13 `ok_*.out` and 3 `.oblig` gain obligations or `ens` lines (no proof was lost), 3 `bad_*.err` lose lines
  (`bad_shr_neg` and `bad_square` report only what is really open), 2 mutants name the new tag. The mutant `r12-rename` now turns off both producers of R12.

Evidence. `check_proof.sh` 317 pass, 0 fail -> 385 pass, 0 fail. Random test (not in the repository): programs with random operators, guards, loops,
calls and edge arguments; each one the kernel accepts runs with all run-time checks on, for up to 12 argument tuples. The last version
of the generator: 396 accepted programs of about 6250, no trap 71 and no exit 63 (earlier versions of this change: 648 more, none). The same test with the premises removed from the generator finds 51 such programs in 12 seconds.

Open. The generator facts are not checked by the kernel (D-M17), and Lean does not prove that an unassigned parameter keeps its value through a body. An
upper bound of a product of two variables (`a*b <= 100` from a, b <= 10) is not derived, except for a square (D-P76) or from an equality. (Closed
for one product of two hyps by rule R16, D-D16 of `rux-data-types-plan.md`.) Constants above 2^24
stay opaque in contracts. A requires `a == 1 || a == 2` is proved at the call and gives no fact in the body. An ensures over a region gives
no fact after the call.

Facts of phase 3 of the data types (D-D10, D-D19 to D-D27). At the entry of a generic function: 1 <= size_of(T) <= 65536. For each parameter
`p: Pool<T>`, with W the words of the common region, C the words of the `i64` fields and M the number of T elements: p >= 0, W - p >= 0 and
8 * (W - C) - 8 * p - M * size_of(T) >= 0. All of them are obligations at every call, so they are not assumptions of the program. After the two
obligations of an index `p.items[i]` they are hyps of the address obligation. The ensures of a trait operation are hyps after its call
(tag `ens`) and obligations at each return of each impl.

## 50. D-P85: the coefficient search skips codes that cannot cancel

`ob_cert` tries the coefficient vectors in numeric order (D-M14, D-M21, D-M37). `ob_search` keeps that order and takes the same first vector, but it
skips a block of codes when the high digits of the block already rule it out: for some symbol, or for the constant, no choice of the lower digits gives a
sum of zero, or a negative one. `ob_mask_ok` still decides every code that is not skipped. A coefficient above 2^40 in absolute value turns the skip off
for that certificate, and a constant above 2^40 turns off the skip on the constant, so a sum that wraps is decided as before. Reason: 93% to 96% of the
time of the generator was in this search. Consequence example: the module `staff/page.rux` of `examples/employee` took 3.2 s and takes 0.25 s; the
obligations are the same bytes. The search of the cheap mode (`ob_cert9`) is not changed.

## 51. D-P86 to D-P91: `loop`, `switch`, `break` and `continue`

- D-P86. A jump carries its own state. At each `break` and at the end of each `switch` arm the generator records the variables, the region versions, the
  region lengths and the facts of that path. After the statement a variable that has the same symbol on every path keeps it; another one gets a new symbol with
  the smallest and largest constant of the paths, when all are constants. A fact stays only if every path has it. Consequence example: `if x < 4 { break }`
  proves `r[x]` after a loop when it is the only way out, and not when a second `break` has no such test (`refuse_two_breaks`).
- D-P87. `continue` is a path to the head, so the `invariant` and the counter facts are proved at each `continue` too. At the head of a loop everything that the
  loop can change is unknown. A counter bound is found only when the first statement of the `loop` is a `break if`, or an `if` that leaves
  the loop. The `invariant` clause of `loop` is D-P92 and the bound of `break if i == n` is D-P93.
- D-P88. The selector of a `switch` without `else` must be proved to lie in the range of the cases (obligation kind 11), and a gap in the cases is refused.
  Cases that name every member of one enum are accepted without it. An enum is not a type, so the path on which no arm runs still counts after the
  `switch` (`refuse_switch_enum_no_arm`). With `else` there is no such obligation: the jump table sends every other value to `else`.
- D-P89. The four statements are in the second attempt of `ruxc` (`--oblig-data`, `--oblig-jumps`), not in `--oblig`. A refusal by the kernel in the first
  attempt is final, so programs that build today with `--allow-unverified` would stop building. Cost: `check_proof.sh` uses `--oblig` and does not
  cover them; `check_jumps.sh` does. `--oblig` still writes the same bytes as before.
- D-P90. The `invariant` is proved at the end of the body for the variables that it names, not for a `let` in the body with the same name. Before, the kernel
  accepted a loop that sets `i = 100` against `i < 8` and then writes `let i = 0` (`refuse_shadow_invariant`; the run-time check still stopped it),
  and refused the harmless opposite. This changes every loop, not only the new statements.
- D-P91. A `switch` on a union region and jumps out of a `lease` block were out of the slice. They are in it since D-P94 and D-P95.

Evidence. `check_jumps.sh`: 44 cases, 38 of them written before the change (2 passed then). Random test (not in the repository): programs with nested loops, switches and jumps
run and give the values that reach a point; the generator must not prove a bound that leaves out one of them. 0 wrong in 8000 on the last version. Nine generators
broken on purpose: the cases find eight; the ninth only gives up counter bounds. The generator facts are still not checked by the kernel (D-M17).

## 52. D-P92 to D-P98: invariants of `loop`, exact exits, leases, unions, and the trust of the kernel

- D-P92. `loop @bound(n) invariant e` has the obligations of the `while` clause: on entry (kind 3), at the end of the body and at each `continue` (kind 4),
  and the run-time check at the head when the program is not proved. At a `break` the invariant is not proved again and stays only as far as the path has it.
- D-P93. `break if i == n` as the first statement of a `loop`, with one step `i += 1` and a constant start c, gives `c <= i` and `i <= n` as invariants that
  the kernel checks (kinds 3 and 4), and then `i <= n - 1` after the test. n is a literal, a constant, a length or a variable the loop does not change. When
  n >= c cannot be proved on entry nothing is added, since then the counter can start past n. A step of 2 gives nothing: it can jump over n.
  `while i != n` is not changed, because `--oblig` must write the same bytes.
- D-P94. `break`, `continue` and `return` may leave a `lease` block. Each lease that the jump leaves is ended before the jump, the inner one first; a return
  value and the ensures are evaluated before that. The verifier compares the lease state where paths meet, at the head of a loop and at the exit of a function,
  so an edge without its end is refused by a second tool (`verr_lease_break_open`). Other choice: refuse the jump. Not needed, since the lease state has this
  check. Still refused: `return` out of a lease in a `coro fn` and in a kernel.
- D-P95. `switch R[i]` over a union. An element is w = 1 + the largest payload words: the tag (the position of the member), then the payload. The obligations are
  0 <= i <= N - 1. In the arm of member k the tag is k and the payload names are readable values of which nothing else is known. A name of another member has no
  syntax. `R[0] = E.b(5)` does not give p == 5 in the arm. Without `else` every member needs an arm, and the path on which no arm runs still counts.
- D-P96 (replaces D-P26). A monomial is named `mono$LEN$A$B` after its pair and the kernel compares the two. Before, `mono m a c` could stand for the name that the
  goal uses for a * b, and the kernel accepted `a * b >= 0` from a >= 0 and c >= 0 (`mutants/mono_wrong_pair`). Other choice: a certificate line for each product.
  More lines and a larger kernel for the same check. A pair whose names together pass 256 bytes has no monomial, so the product is opaque.
- D-P97 (kernel fault, fixed). Declarations are definitions: one per name, no cycle. The kernel accepted `store` with the stored value `n + 1` where n is the cell that the store makes,
  and from hyps that hold it proved -1 >= 0 (`mutants/store_cycle`). R3, R4 and R11 accepted a declared product as the universal
  variable: with a = 2 and b = 3, `a * b <= 7` is true, and the induction over the name of a * b gave `x <= 7` for every x (`mutants/induct_over_mono`, `forall_over_mono`).
  The generator writes none of these; they matter because the kernel must not rest on that.
- D-P98. Inventory of the trust: `rux/proof/README.md`, "What the kernel takes on trust". `cell` and `store` lines are still the claim of the generator.
  Risk, shown with a generator broken on purpose: one that leaves out a store, or writes the value 3 for it, makes the kernel accept
  `bad_split_frame`, whose ensures is false. What is missing for a check: (1) the statements of the program in the `.oblig` file, from a source that is not the
  obligation writer; (2) a state for each region at each point: branches, loop heads, calls, leases and moves each make a new state; (3) the statement that the
  versions of the file refine these states, in Lean: `RulSem/Kernel/R14.lean` assumes one memory that fits all lines (`CellDecl`) and does not relate it to a
  program. Not started: a check of only a part would look like a guarantee.

Evidence. `check_jumps.sh` 44 -> 93 cases, `check_proof.sh` 418 -> 433 (15 mutants, all accepted by the kernel before). 0 programs lost their proof. Random programs with exits on `==`, leases
and unions: no wrong bound proved. Expected outputs changed: files with a monomial (its new name, and the order of terms that follows from it), and
`err_lease_break`, `err_lease_return`, which recorded the rule that D-P94 removes.

## Comparisons of `f64` in `ensures` and `invariant` (2026-12-26)

- D-P99 (generator fault, fixed). D-P81 refuses a comparison of `f64` in a `requires`. In an `ensures` or an `invariant` such a comparison was left out without a word when it stood
  next to a part that gives a fact, or alone in an invariant: `ensures result == 0 && x > 100.0` was `proved 2` and `f(0.5)` stopped with exit code 63. Now the generator refuses every `f64`
  comparison there, so `ruxc` stops, and `--allow-unverified` builds the program with its run-time checks. Tests: `tools/cost/f64/wrong_*.rux`. No other `.rux` file of the repository
  changes its output, in any of the modes. Other choice: assume them with a tag, as in D-P81.
- Open, found with it. The same hole exists for `!=` on `i64`: `ensures result == 0 && x != 5` and `invariant 0 <= i && x != 5` get no obligation for the second part and are built as
  proved; the run-time check stops the program with exit code 63 for x = 5. Not changed here: the decision was about `f64` only. Fixed by D-P107.
- D-P100 (plan `cost-coverage.md`, M1). After an `if` the generator keeps, for a variable that an arm assigns, only a new name with no fact. When the `if` is the last statement of a loop
  body and a part of the invariant cannot be shown from the merged facts, the generator now writes that part once per path, each with the facts of its own path. This runs only where the
  program was refused before, so every other certificate keeps its bytes. A path must give the same number of parts as the merged state, else the merged obligation is written and refused.
  The first version, never committed, lost a path: the goals of the later parts lie above the facts and were overwritten (see D-P101). The kernel accepted that certificate, because it checks the obligations
  that it gets, not that all are there. `tools/cost/random_paths.py` found it, and `log/wrong_merge_goal.rux` is the smallest case.
- D-P101 (generator fault, fixed; older than the cost work). The parts of an invariant, and those of a `requires` at a call, were computed first and kept in the slots above the facts. A fact
  that the proof of one part pushes (a law of `math::min`, `math::max`, `ilog2`, `pow2`, or a square lemma of D-P76) was written over the next part, so that part got no obligation.
  `invariant math::min(i, n) <= n && 0 <= x && x <= 2` with x = 7 was `proved 52`, and the program read outside its region. A program without ghost functions is touched through the square
  lemma: `invariant y * y <= 81 && x <= 2`. The parts are now kept in a table of their own (`ob_hold`). Tests: `tools/cost/lost/`, and `random_paths.py` with square parts finds it too.
  One accepted program had a certificate with a missing part: `cost/ghost/ok_invariant.rux`, 28 obligations before and 30 after. No other program of the repository changes.
- D-P102 (plan `cost-coverage.md`, M2 to M4). When no rule shows a goal with `pow2`, the generator tries products of two hyps (rule R16). For a goal R - t * pow2(k + 1) and a fact
  R - s * pow2(k) it shows s - 2 * t >= 0 and multiplies it with pow2(k) >= 0, and t with 2 * pow2(k) - pow2(k + 1) >= 0. For `pow2(0)` in a product it multiplies with 1 - pow2(0) >= 0;
  the generator does not replace it by 1, so nothing is added to the trust. For a goal k <= ilog2(n) it writes the induction of `packages/math/laws/le_ilog2.oblig` into the certificate of the
  program (rules R3, R9, R11, R5) and uses it. No rule and no law is added to a checker. The general steps are written once per file and once per logarithm.
  This runs only where the program was refused before. Tests: `tools/cost/log/`. Only refused programs change their message: `log/open_search` (`requires 0 <= n`) is refused because the
  bound of the iterations may be below 0, no longer because of the iterations: inside the loop n is at least 1, so that part is now shown.

## Crash-proof plan P1: divisors, `!=` facts and region lengths (2026-12-27)

`doc/design/crash-proof-plan.md`, P1. Tests: `rux/tests/crash` (built through `ruxc`, as a user builds; `run.sh`).

- D-P103 (trap 72). An integer `/` or `%` has an obligation that its divisor is not 0, proved on one side as for a `requires b != 0` (D-P81): b >= 1, else
  b <= -1 (kind 24, `the divisor of this division or remainder may be zero`). On the side b <= -1 the least i64 divided by -1 also stops the program with 72, so that side
  needs b <= -2 or a >= -16777216, the bound of the proof slice (kind 25). A float and a vector of the pipeline are not checked: they do not trap. A constant divisor
  other than 0 and -1 writes nothing. Other choice: leave division to the run-time check. It stops the program with 72, which the plan counts as a crash of class A.
- D-P104. A guard or a `requires` `d != 0` whose sign is not known gave no fact (D-P81). It now gives d * d >= 1, which holds when d != 0, so every reader of the
  fact stack may use it as it is (it is a fact like the others, with tag 1 or 3). When a divisor, or a `requires x != 0` at a call, cannot be shown on one side, the
  generator looks for that fact and writes the goal twice: once with the fact x >= 1 and once with x <= -1. The split itself is the generator's step: the kernel checks
  each side, not that the two sides cover x != 0. This is the trust of every fact of a guard: the kernel checks the obligations it gets from their hyps. An invariant
  `!=` gave no such fact, because that part of an invariant was not proved (after D-P99); since D-P107 it does. Rows of the fact (x * x) that do not fit give no fact.
- D-P105 (trap 74). `new(r, n)` has the obligations min <= n and n <= max of r, and `grow(r, n)` 0 <= n and len(r) + n <= max (kinds 26, 27), the checks of
  RegionNew and RegionGrow in `rux/x6/gen.rux`. At the start of the entry function every region holds min elements (the program has just started), so its length
  is that constant and `grow` at the start of `main` is shown. A worker starts with fresh regions too, but it may also be called as a plain function, so it
  gets no such fact (since D-P111 it does when only `spawn` starts it).
- Programs that change: over the 2623 `.rux` files of the repository (each built as `ruxc` builds it, with the program's modules), 42 that the kernel accepted
  are refused now. All are trap or refuse tests (`tests/attack`, `tests/attack_div`) or the new `tests/crash` cases, except `tests/rux/task_block_read` and
  `tests/attack_div/ok_thrspawnloop_02_churn` (a worker grows its region; neither is a proved test). Code that the proof could not see through was given the
  guard or the contract that it meant, with the same output:
  - `stdlib/zig`: `u64::div` and `big::div` (`return` after `panic`, which the generator takes as a call that returns), `width` of `ArrayList` and `Deque`
    (`ensures result >= 1`), the `grow` of `store.rux` (a guard that always holds), `bytes::push_int` (counts down from 10^18 and skips the leading zeros,
    in place of `div * 10`, which the proof cannot bound), `duration.rux` (`unit` ensures `1 <= result`; `tail` tests `1000 <= unit`, the same as
    `1 < unit` for its powers of 1000).
  - `rux/vf/ctl.rux` (`smul` tests `a == 0` in the condition, not through a `bool` variable), `examples/employee/staff/out.rux` (`number`, as `push_int`).
  - Tests: `rux/tests/rux` `sz_small`, `sz_u64`, `rp_grow` (a real overflow of max on a second call), `std_edge_pq_ties`, `std_edge_pdq_ties`,
    `std_edge_sort_pdq_ties`, `std_big_int` (a `requires` on the divisor), `rux/tests/proof/ok_len` (its `grow(out, 1)` passed max 1024 for an input of
    1024 bytes). The `.out` of seven `tests/proof/ok_*` programs count the new obligations, and `bad_div_zero.err`, `bad_div_quot.err` start with the divisor.
- D-P106 (trap 73). The proof has no facts on f64 values, so `i64(x)` of an f64 cannot be shown in range: the lowering marks the call (A_E = CV_F2I) and the
  generator writes an obligation that cannot hold (kind 28), whose help names `i64_sat(x)`. `i64_sat(x)` is a new builtin that does not trap: NaN gives 0, x <
  -2^63 the least i64, x >= 2^63 the greatest, any other x its value truncated toward zero. It lowers to compares and `If`s around the same `Cast`, with the result
  in a hidden local; the Cast runs only for -2^63 <= x < 2^63, so the ISA and the backends are unchanged. The f64 compares are false on NaN, which every backend
  keeps. `--dev` keeps `i64(x)` with its run-time check (trap 73). `u8(x)` and the sized integers already refused an f64 operand. Not covered: `op_Cast` in raw
  `op_` code. Over the repository, 9 programs that the kernel accepted are refused now: the new crash case and 8 that convert an f64; those now call `i64_sat`
  (`tests/rux/f32_arith`, `rec_arr_local`, `rec_arr_types`, `std_complex`, `std_edge_complex_limits`, `std_random`, `port_check/f64_extern/let_local`, `param`,
  and `stdlib/zig/complex.rux`, whose square root converts its scaled value), with the same output.
- D-P107 (generator fault, fixed; chore plan B1). The parts of an `ensures` or an `invariant` that give no fact (a `!=`, a `||` beside another part, the negation
  of an `&&`, a bool value) were left out without a word when another part gave one: `ensures result == 0 && x != 5` was proved, and `invariant 0 <= k && k != 0`
  even gave the fact k >= 1. Now each of them has its obligation, written as the same part of a `requires` at a call (D-P81, D-P104: one side, else each side of
  a `!=`), of kind 8 at the return, 3 at the entry of the loop and 4 after its body, there once per path of a last `if` when the merged state does not show it
  (D-P100). A part of another form is refused ("the proof slice cannot show this contract"). A `!=` of an invariant now gives the fact of D-P104 in the loop and
  after it, and a `!=` of an ensures gives it to the caller. A disjunct of an `ensures A || B` with a `!=` is refused, no longer read without it.
  Tests: `rux/tests/crash/c63_*`, `s63_*`.
- D-P108 (chore plan B6). `std::panic()` was a function with a result whose loop passes its bound, so the generator took it as a call that returns, and
  `if x == 0 { std::panic() }` gave no fact after it. It is `noreturn` now. An empty `loop` without a `break` has no way out but its bound, so it may end a
  `noreturn` function (as `sys_exit` does) and ends a path for the generator: `loop @bound(1) { }` is the stop with trap 70 that needs no capability. Any
  other loop still does not count. Tests: `rux/tests/crash/s72_panic_guard`, `rux/tests/rux/nr_loop`, `err_nr_loop_body`.
- D-P109 (chore plan B3, D-CH1). `@bound(N)` is proved. The generator (`rux/rx/lb.rux`, `obc_c.rux`) gives the loop a count K of the completed iterations and a measure m that
  falls. The candidates are b - a for a test a < b or a <= b (also in a `break if` or an `if` that leaves, at the top of the body, negated), and v or -v for a variable that the top of
  the body steps. At the first way back to the test it takes the first candidate for which both goals hold, and it writes them at every way back (kind 46): m now <= m at the head - RATE,
  and K + 1 <= N, the second with the hyp m at the head <= m on entry - RATE * K. That hyp is the invariant that the first goal keeps (at the first test K = 0 and m is its value on entry);
  as for the other loop invariants, the generator makes the induction and the kernel checks each step. RATE is the fall of the measure when one statement alone changes it by a constant,
  else 1. After an `if` at the end of the body the goals are written once per path (D-P100). With `iterations K <= E` the goal E <= N is enough when it holds. No kernel rule is added.
  Not proved: a bound below a logarithm that the clause gives (`iterations k <= ilog2(n)` with `@bound(20)`, n <= 64): the measure needs N >= 64 there, and a larger N costs nothing.
  A `then` branch that leaves no longer makes the variables it sets unknown after the `if`.
  Programs that change: the loops of `stdlib` (182), `examples/employee` (10) and the test programs whose limit was a field or a parameter without a limit got a `requires`, a guard before the
  loop or a counter with `std::panic()` (the same exit code 70, now written in the program). A bound below an exact number of tries is a compile error now.
- D-P110 (chore plan B3, D-CH1). `@depth(N)` is proved (`rux/rx/dp.rux`). The functions of the circle of calls through f get one measure over their parameters: an argument or the distance of
  two. Its limits L and H are read from the `requires` and proved at the start of each function of the circle; at each call round the circle the measure moves by one or more, always the
  same way (kind 47); and N >= H - L + 1 + the longest chain of calls below the circle, a function with `@depth(M)` counting M. A function that calls through a table counts all its members,
  and a function with an unbounded recursion below it is refused. Recursion without `@depth` needs `cap DIVERGE`, as a loop without `@bound` (trap 78 is left for it;
  the frames above the circle and the size of the frames are not counted here but by vfy, D-P113).
  Tests: `rux/tests/crash/c70_*`, `s70_*`.
- D-P111 (chore plan C8). A worker fn that only `spawn` names starts with empty regions: it always runs in a new thread, and vfy lets it use only regions with min 0. So the length of each
  region is 0 at its start, as it is min for the entry function (D-P105), and `grow(r, n)` with n <= max is shown there. The condition is on the whole program (`ob_only_spawned` in `rux/rx/ob5.rux`): one
  plain call, `io_async`, `io_concurrent` or `group_async`, or any `fntable` in the program, and the worker gets no fact. (The three `io` forms call the worker in the same thread under
  `Io.blocking`. That call gets empty regions on Linux x86_64 only, `rux-io.md` "Inline tasks do not share regions", so the fact would be false on Windows.) There
  `new(r, n)` in place of `grow` needs no fact. Checked by a run: a thread sees `len(r) == 0` while main holds 5 elements. Tests: `rux/tests/crash/s74_worker_spawned`,
  `c74_worker_called`, `c74_worker_async`.
- D-P112 (chore plan B2, found open by C7). The `requires` of a worker fn was no obligation where the worker is started, and the body used it as a fact: a program was built as proved and
  its worker ran with an argument that breaks the contract, without the check of `--dev` (exit 63), so it could reach 71 or 72. `ob_start_reqs` (`rux/rx/obc_c.rux`) writes the obligations of a
  plain call at `spawn`, `io_async`, `io_concurrent` and `group_async`: any builtin with the name of a worker fn or a coro fn among its arguments, the values after the name being those of the
  function (a coro fn takes no contract today). The cells and the lengths are forgotten first, since the new thread has regions of its own. No program of the repository changes: none had a
  worker with a `requires`, except two of `tests/attack`, which is built without the proof. Tests: `rux/tests/crash/c63_worker_*`, `s63_worker_start`.
- D-P113 (crash-proof plan P4, code 78). A program without `DIVERGE` cannot stop with trap 78 any more. `vfy` (`rux/vf/depth.rux`) reads every call of the image, also those through a
  table, and gives each function the most frames and the most frame units from its entry on (72 and one for each node, as the back end counts them at run time). On a circle of calls a function
  with `@depth(N)` counts N frames and max(N * U, (N - 1) * U + X) units: U is the largest frame of the circle, X the most units of a chain that leaves it. The entry function (each export of a
  shared library) must stay within 4096 frames and 1048576 units, else the build is refused, with `--dev` too. For a self-recursion the limit is exact: for the function of `c78_frame_units` the largest
  N that builds is the largest N that runs (1959). For a circle of a small and a large function it is not, as each frame counts as the large one. No program of the repository changes.
  With `DIVERGE` nothing is checked here and the run-time check stays. Tests: `rux/tests/crash/c78_*`, `s78_*`.
- D-P114 (crash-proof plan P4, code 76). `call T[i](args)` had no obligations: the generator refused every program with such a call, also one with a correct guard, so only
  `--allow-unverified` built it. It was a gap, not a decision. Now (`ob_ccall`, `rux/rx/obc_c.rux`) the index has the two obligations of a region index (kind 1, the length is the number of functions of the
  table), and since any function of the table may run, the call has what a plain call has for each of them: every `requires`, and the fall of the measure on a circle with `@depth` (D-P110). The
  cells and the lengths are forgotten as at any call, also when the call stands in a loop. The value is unknown: an `ensures` of the functions gives no fact. No kernel rule is added.
  A function with `cost` still refuses the call. A circle through a table needs `cap DIVERGE` even with `@depth`, since vfy takes a table with a later function as unbounded; `cap auto` now adds it
  for that circle too (`ft_edges`, and the oracle). Tests: `rux/tests/crash/c76_*`, `s76_guarded`, `c63_table_requires`, `c71_table_*`, `c70_depth_table`, `s70_depth_table`.
- D-P115 (crash-proof plan P4, code 70). Two gaps of the bound prover (D-P109), closed in the generator alone; the kernel checks the same rule R1 with the same limits.
  (1) A step of 4096 below 2^23 was refused with `@bound(2048)`, its exact count. The certificate exists (coefficient 4096 for the negated goal, sum -1), but the simplex met an entry above 2^31,
  and its retries divide the constants by 2^6 and 2^12, which loses that last unit. After them `ob_lp` now tries once more with the negated goal multiplied by the coefficient of its symbol in another fact
  (`ob_lp_factor`), so the entries stay small. `ob_coef_ok` and the kernel check the coefficients as before. Still refused: a limit of 2^24, since the kernel takes no number above it.
  (2) `KEY.len` of a data key was unknown to the prover. When the value is one string the lowering counts its bytes as the assembler does (`size::key_len`) and the generator takes that constant, in a loop
  test, a contract or an index. `KEY.off` and `KEY = hex "..."` stay unknown. The count is a fact that the generator states, like the value of a `const` or the length of a region: the kernel does not see the source.
  Tests: `rux/tests/crash/s70_bound_step`, `c70_bound_step`, `s70_bound_key`, `c70_bound_key`; `rux/tests/traps/t74_memory.rux` has its exact bound now.

## D-P116: a proved build leaves out the checks of `ensures` and `invariant` too (2026-12-29)

D-P77 left out only the check of `requires`. The other contract checks stayed, and in a hot loop they cost as much as the work: the proved build of the
FTLC hasher port ran 1039M instructions against 540M without the clauses. The x86-64 code has no other run-time safety check now, so `--proved` skips
the check of each `ensures` (at a return) and of each loop `invariant` (at the loop head) as well: each has its obligations (on entry, at the back edges,
at each return), which the kernel accepted. `--dev`, `--allow-unverified` and `--shared` builds keep every check.
What is lost: `requires` has a generator self-check that each clause has its obligation (D-M26); `ensures` and `invariant` have none, so a
generator that leaves one out is no longer stopped at run time (D-P98).

## 55. D-P120: an `if` in the middle of a loop body

Before: after an `if`, a variable that an arm assigns has a new name with no fact (D-M5), so an invariant that needs it was refused, unless the `if` was
the last statement of the body (D-P100). `if c { paid += 1 }` followed by `i += 1` could not keep `paid <= i`.

Change (generator only, `rux/rx/spec.rux`, `pth_*`; no kernel rule): when a loop body has an `if` with statements after it that assigns a variable, the
body is walked a second time, once for each path through its `if`s, and the facts at the end of each path are kept as the paths of D-P100. The merged
obligation is still written first in the generator; the paths are used only for a part that the merged facts do not show (`ob_emit`, `pt_try`).

Where it runs: `while` and `loop` with an invariant made of integers, names and operators; no cost clause, list iterator or resize; no loop, `switch`,
`break`, `continue` or `lease` in the body; at most 6 `if`s (64 paths). Elsewhere nothing changes.

The walk emits the obligations of the body again, so certificates of programs that match the rule grow, also when they were accepted before.

Trust: as with D-P100, the kernel checks the obligations it gets, not that every path has one, and a proved invariant is not checked at run time
(D-P98). A walk that misses a path would accept a false invariant. The walk keeps the names of an arm's variables while it walks the statements after
the `if` (`ob_vars_hold`), because those may declare names in the same places; the first random test run found this.

Not covered: an `ensures` of a function after an `if` that is not in a loop (`var d = 0; if c { d = 1 }; return d` still cannot show `d <= 1`).

Evidence: `rux/tests/proof/ok_if_mid*.rux` (6, refused before) and `bad_if_mid*.rux` (5, false invariants, still refused). Random programs with nested
`if`s, returns, shadowed names and calls, compared with a simulator over n, m in 0..8 (scripts not in the repository): 0 accepted programs with a
false invariant in about 70,000, and about 13% more programs accepted than before. `check_proof` 520/0, `check_jumps` 93/0, `rul test rux/tests/rux`
1297/0, `check_x64`, `check_x64_checked`, `check_modules`, `check_depth`, `check_traps` pass.

## 56. D-P121: a read past the cell table is still the same value as the read before it (2027-01-01)

Found with `bytes::push_fit`: a `requires` on a struct field could not be used in the body of its function when the module was checked on its own, and
whether it could depended on which functions stood before it. The cause: the generator keeps 64 cell atoms for a whole program (the kernel reads at
most 64 `cell` lines), and a read past them was a new unknown value each time, so the fact of the `requires` and the `let n = q.len` of the body spoke
of two different values.

Now a second table (`ob5::rf_atom`, 1024 entries, a ring) names a read past the 64: the same region, version and index give the same atom. No `cell`
line is printed for it, so no frame rule speaks of it and the kernel is unchanged. A write still makes a new version: `err_requires_field_many_cells.rux`
(a call, a store, another arena) is refused, `requires_field_many_cells.rux` is accepted.

Still limits of a whole program at the time of D-P121: past 64 cells or 32 stores, what a store wrote is not followed to a later read (the read is a value of its
own), so a proof that needs the written value can be refused. D-P122 raises both.

## D-P122: 256 cells and 128 stores (2027-01-02)

The kernel, the generator and the second checker now take 256 `cell` lines and 128 `store` lines (before: 64 and 32). Four times, as the run that raised the
other limits did. Cost: 1792 more words in `r_ob`, 4096 more in the kernel's `r_spec`, and longer linear searches in a program that uses the room.

In `r_spec` the four tables of declarations now have no slot in common. With 128 `rapp` lines the table of `rapp` records (2752 to 3263) ran over the ghost
table (2944 to 3199): a file with more than 48 `rapp` lines and an `ilog2` or `min` line was refused as "one name has two declarations". It was never
accepted wrongly, since a shared slot is declared twice. Test: `format/rapps_ghost`.

Tests: `proof_many_cells_stores.rux` (60 functions that store twice and read the first value back: refused by the old generator), `format/cells_257`,
`format/stores_129`.

## D-P123: `cap(..)` on a function and a test (X2, 2027-01-02)

`fn f(..) -> T cap(A|B)` and `test "name" cap(NONE) { .. }` limit the capabilities that the function and everything it calls may need
(`rux-test.md` section 9.1). A check of `rux` only: the verifier, the kernel and the certificates are the same, and a program gives the same
bytes with and without the clause. `pkg::pk_fncaps` walks the call edges and capability tables that the package check has (`PK_N`, `PK_A`,
`PK_E`), now also filled when a function has the clause, with new edges at `spawn`, `group_async`, `io_async` and `io_concurrent`. A reached
`__gpu_*` function needs `GPU_DISPATCH`. Tests: `rux/tests/rux/cap_fn*.rux`, `err_cap_fn*.rux`.

## D-P124: `rux.lock` (2027-01-02)

Package phase 2 (`package-plan-2-3.md`). `rx/sha.rux` is SHA-256; `mods::pk_lex` hashes the bytes of each `package.toml` and package file
that is compiled, `rx/lock.rux` makes the text of the lock from them and refuses a build when `rux.lock` is there and differs.
`rul lock` writes it. Tests: `rux/tests/package/lock/`, run by `check_package.sh`. The kernel and the verifier are unchanged.

## D-P125: tests of a property (X1, 2027-01-02)

`test "name" (g: Gen) { .. gen_int(g, lo, hi) .. }` (`rux-test.md` section 8). `rx/tst.rux` writes the function with `let g = 0` and calls
`__rux_rt::gen_int`, whose contract (`requires lo <= hi`, `ensures lo <= result <= hi`) the proof kernel checks in `ruxtest.rux`, so a
`@proved` property test can use a generated number as an index. `rul test` (`cl/rtest.rux`) makes the tapes, shrinks a failed one and prints
the command that runs it again. The kernel and the verifier are unchanged. Tests: `tests/ruxtest/fixtures/prop.rux` in `check_rul_test.sh`.

