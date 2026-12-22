# Plan: generalising the Rux kernel (draft, for selfhost/design/rux-kernel-general.md)

Status: DRAFT. Not yet recorded in the repo. Run 8 (agent 113cf436) is working in the same worktree; this file
moves to selfhost/design/ after run 8 finishes, to avoid a conflict.

## 1. Where the kernel is now

- Closed rule set R1-R9 (rux-proof.md): R1 linear arithmetic (Farkas, tightening), R2 substitution (with
  monomial atoms, D-M32), R3 induction (single and pair, D-M35), R4 bounded forall, R5 case split, R6 select/store
  for regions (D-M12), R9 spec-fn unfolding (D-M22/D-M28).
- Propositions are integer facts over atoms. No types inside the kernel. No lists, no existentials, no
  unbounded quantifiers except induction.
- Certificates are produced outside the kernel (generator), checked inside. This already matches the Rattle
  pattern: a tactic produces a term, the kernel checks it.

## 2. What we take from Rattle

1. A tactic is outside the trusted base: it produces a certificate, and the kernel checks the certificate (tactic.rs:
   "a rule takes the goal and gives a term ... the kernel checks like any other"). Rux already does this; keep it.
2. Automation as a named ruleset: `auto` is a fixed set of proven lemmas used to rewrite the goal (Auto.antt). Rux
   equivalent: a ruleset file of R-lemmas, each proven once, applied by the generator. No ad hoc search.
3. Separate decision procedures: in Rattle, `tauto` (Tauto.antt, in the AnTT library) is a tactic outside the kernel that
   reifies atoms and produces a proof. Rux equivalent: a generator tactic that produces R5 case splits whose leaves are
   R1 certificates. It adds no kernel rule.

What we do NOT take: the full dependent type theory as the kernel. It is the main source of Rattle's expressiveness
and of its trusted base (AnTT). The rattle README calls it research preview, not audited. Rux keeps a small kernel.

## 3. What we take from Lean

1. A small kernel with few rules, all checkable by reading. Lean's kernel is a few thousand lines; ours must stay
   smaller than the rule text in rux-proof.md (one page per rule).
2. Types as terms checked by the kernel (Lean's model), only where needed. For Fin N (D-P11) this is a predicate
   carried by the value, not a new kernel sort.
3. Definitional equality by reduction (Lean's whnf). Rux's equivalent is R9 unfolding of spec fns, already present.
4. Mathlib-style library separation: the kernel is fixed, lemmas live in packages/math as checked certificates
   (D-M36). Keep this split.

What we do NOT take: Lean as the kernel for business proofs (rejected by the user). Lean stays a test oracle.

## 4. Target shape of the kernel

| Layer | Content | In TCB? |
|---|---|---|
| K-core | R1, R2, R3 (single, pair), R4, R5, R9; R6 is a generator-written fact (cell), not a rule (rux-proof.md 'Why not a kernel rule') | yes |
| K-types | none in the kernel: Fin N lives in the generator (D-M39); Vec<T,n> later (D-P12) | no new kernel rule |
| K-rules | the ruleset file: each lemma is a certificate checked by K-core | yes for checking, no for choosing |
| L-tactics | generator, auto-like ruleset application, tauto-like propositional | no |
| Library | packages/math lemmas, business lemmas | no (checked) |

## 4b. Review fixes (Opus review, read-only)

- B1: each gap that adds a kernel rule (G7 via D-P14, G9 via D-P15, G10 via D-P16) needs its own D- decision with a TCB
  size. The earlier line 'no kernel rule added' in section 6 is withdrawn.
- TCB budget: proof/oblig.rux is 2850 lines against a 600-line target (rux-proof.md:78). A budget decision (D-P17) is
  taken before G7: G6 (audit) comes first, and each new rule is charged to the budget.
- G2 (Fin N) is DONE (D-M39, rux-proof.md:603).
- Rattle, corrected: `Auto.antt` declares `pub ruleset auto`, but its text does not show that it 'rewrites the goal'
  (the review could not confirm that). Rattle also has other rulesets (`with_lists`, `with_powers`, `with_exact_clones`).
  Do not cite these as known behaviour until read.

## 5. Phases and gates

- G0: this plan recorded in selfhost/design, reviewed. Gate: spec file exists; decisions listed.
- G1: ruleset file. A lemma is a checked certificate with a name; the generator applies only named lemmas. Gate: a
  rewrite using an unnamed lemma is refused; a mutant of a named lemma is refused.
- G2: Fin N (D-P11) implemented. Gate: as in run 8.
- G3 (REDEFINED after review: the old gate was not expressible in IR). The generator splits a propositional goal into
  R5 cases; each leaf is an R1 certificate. Gate: a goal needing a two-case split is accepted; a case with a wrong leaf
  is refused. No new kernel rule.
- G4: lists and existentials are NOT added to the kernel. An existential is discharged by naming a witness in the
  certificate, checked by R2. Gate: `exists` as a witness passes; a wrong witness is refused.
- G5: Vec<T, n> (D-P12), only if a business requirement needs it (decision by the user). Gate: as D-P12.
  Model: Lean 4 (v4.37, checked with #print in lean-proof): `structure Vector (α) (n)` with fields `toArray : Array α`
  and `size_toArray : toArray.size = n`. `List.Vector α n` is the subtype `{ l // l.length = n }` over List. So Lean's
  core model is an Array plus a proof of length, not an inductive over lists. Rux cannot copy this: it has no
  inductive types and no generics with value parameters. G5 therefore needs first (a) generic parameters with values (`n` in `Vec<T, n>`), (b) arithmetic on
  them in the type checker (`n + m` for append), and (c) a definition of Vec as a record of a fixed-length region
  plus a length fact, not an inductive type. (c) keeps the kernel unchanged: the length is a fact about a region
  (R6 select/store), not a new sort. Ops to define: append (length n + m), index (Fin n, from G2), get/set
  (R6), and no constructor other than from an existing region. Gate for G5: append's result type is
  Vec<T, n + m>; index with Fin n passes; a mismatched length is refused at the call site.
- G6: audit of the TCB: the kernel source size, rule text, and each rule's mutant. Gate: no rule without a mutant.

## 5b. Gaps for general mathematical proofs (added at the user's request)

Each gap has a phase, a gate, and the simplest option. Ordering: G7 and G10 first, because they decide whether a
math lemma applies to a running program. G8, G9, G11 next. G12 when a specific lemma needs it.

- G7 (REFRAMED after review). Use of a universal fact (∀) as a hypothesis at a term: needs a new instantiation rule
  (decision D-P14, TCB +1 rule, kernel checks the term is the instance). Before G7 nothing unbounded can be used. Original text: unbounded universal quantifier with eigenvariable. Statement "for all integer x, P(x)": proved by taking a fresh
  x with no hypothesis on it except the stated ones. Kernel: R4 extended to an unbounded domain, side condition
  "x fresh". Simplest option: the certificate introduces x as a name; the kernel checks freshness. Gate: a proof that
  uses x twice with different assumptions is refused; a proof for a fresh x passes.
- G8. Well-founded recursion. A spec fn (or lemma) whose recursion decreases a measure is proved by induction on the
  measure. Kernel: one new rule, induction on a measure given as a term with a decrease obligation. Simplest option:
  restrict to measures that are naturals (`n`, `n - i`). Gate: a non-decreasing measure is refused; a decreasing one
  passes; fib by measure equals fib by structure.
- G9 (decision D-P15, TCB +1 rule). Division and modulo by a constant. Note: R8 is NOT in the repo (only one mention,
  rux-proof.md:151); the rule is new, and its name is R10 to avoid a clash. Original text: Rule: for d > 0, x = d*q + r and 0 <= r < d,
  with q = x / d and r = x % d as atoms. Gate: encode/decode with `/ 256` and `% 256` passes; a wrong constant is
  refused.
- G10 (decision D-P16). The IR bound is |x| <= 2^24 (rux-proof.md:180-182) and 2^63 cannot be written in it
  (rux-proof.md:281-282). So G10 is an IR format change plus big-number arithmetic in the kernel: not 'widen by the same
  rule'. Scheduled after G9. Original text: (the link that makes a math lemma apply to the program). Statement: if every
  operand of a sum, product, or difference lies in [-2^63, 2^63), the i64 operation gives the same value as the
  integer one. Simplest option: a lemma per operator, proved once, and used by the generator when it can show the
  operand bounds (D-M14 already requires 2^24; widen by the same rule). Gate: a program whose operands are bounded
  by its requires passes; an unbounded product is refused with the overflow message.
- G11 (after the D-M40 fix). sum_to is blocked by D-M40 (12-row limit, monomial equality rule, rux-proof.md:629-633),
  and n <= 10 is still open (D-M43). A search alone does not pass the gate; G11 comes after D-M40. Original text: (LP over rationals with integer rounding; D-M37 left it open). Simplest
  option: a simplex search in the generator; the kernel still checks the coefficients, so the search is outside the
  TCB. Gate: sum_to with n <= 1000 accepted by the generator; a wrong constant refused.
- G12. Existential with a named witness. The witness is substituted by an instantiation rule (same as G7, D-P14), not
  by R2 (R2 only replaces inside a pair of hyps, rux-proof.md:357-361). IR has no exists (rux-proof.md:64-66): a new
  line form is needed. Original text: Gate: a correct witness passes; a wrong one is refused.

Non-goals of this plan: a general ring tactic (use G9 and G11 instead), a new sort in the kernel (G7 and G12 use
variables, not sorts), and any change to Rul (D-P13 still holds).

## 6. Risks and limits

- Each new rule grows the TCB. The plan adds rules only through G1 (named lemmas), not through new kernel rules.
- Rattle's `auto` is only as strong as its lemma set. Ours will be too. Expect many small lemmas, not one general
  method.
- Rattle's trust gap (source to MIR) has a Rux counterpart: the generator's obligations come from the AST, not from
  Rul after optimisation (Opus review point 7). This plan does not close that gap; it is a separate decision.
- Lean's strength is a long, tested kernel. Ours has mutants, not years of use. Say so in any claim.

## 7. Decisions needed (lead will take the simplest option unless the user objects)

1. G1 ruleset format: a text file in packages/math, one lemma per block, names unique. (Simplest.)
2. G4: existentials by witness, not by a kernel rule. (Simplest; keeps the TCB.)
3. G5: wait for a business need. (Simplest.)

## 8. Business layer (part of the unified plan; replaces a separate business plan)

Scope: the `biz` repo (`/home/nhanjs/projects/biz`) and the business phases B1-B3 of rux-proof.md. The kernel is in
sections 1-7. Mathematics is in sections 5b and the M layer (packages/math). One plan, three layers: kernel (K), math
library (M), business (B). Each layer depends only on the layers below it.

### 8.1 Current state (verified)
- REQ-001 (balance never negative), REQ-002 (conservation per currency), REQ-003 (each transaction posted once, all
  legs or none): in `req/`.
- Assumptions A-001..A-006 and decisions D-1..D-3: in `model/ledger.md`.
- K0 draft (spec/k0-prop-and-certificate.md): not approved. Treated as approved for B1 only, by the lead's decision
  (run 4 brief), to be reverted if the user objects.
- B1: one-currency ledger with REQ-001 and REQ-002 as run-time contracts (branch rux-proof-b1, commit 8eb072a,
  3 pass). Local only.
- B2: state-transition framework (Init, Step, Inv) and ok_post_tx accepted (branch rux-proof-b2, commit 1657c23,
  2 pass). Local only.

### 8.2 Requirements to evidence (new: B3)
Every REQ has a row in `spec/evidence.md` with: the REQ id, the certificate or test that covers it, the assumptions it
uses, and its status (proved / runtime-checked / open). A REQ with no row is not done.
- REQ-001: runtime contract (B1), proved for fixed accounts (B2 post_tx).
- REQ-002: runtime contract for 3 accounts (B1). Open for n accounts: needs G7 and G8 (kernel plan 5b), and sum lemmas
  in packages/math.
- REQ-003: open. Needs the posting set (ids already posted), which is not in the framework yet.

### 8.3 Assumptions register (new: B3)
`model/ledger.md` A-001..A-006 are the only assumptions. Each certificate names the assumptions it uses by id. If an
assumption changes, every certificate that names it is marked stale. Gate: a certificate that uses an undeclared
assumption is refused by check_proof (same mechanism as the source tags of D-M17).

### 8.4 Error semantics (new: B3, decision D-B8)
- A failed requirement at run time: fail-stop, exit code. The current code 63 collides with a user sys_exit(63)
  (D-M16, D-M38). Decision: business programs use exit code 63 only for a contract failure, and document it in the
  business spec; the kernel plan's decision on a dedicated code stays open.
- An overflow of i64 in a business amount: refused by the bridge (kernel 5b, G10) once it exists; until then the
  amount range is a requires (for example 0 <= amt <= 2^24), as in ok_trans.

### 8.5 Phases and gates (business)
- B1 DONE (local): runtime contracts for one currency. Gate: 3/0.
- B2 DONE (local): transition framework for one post. Gate: 2/0.
- B3 (next, no kernel change): evidence table (8.2) and assumptions check (8.3). Gate: every REQ has a row; a
  certificate with an undeclared assumption is refused.
- B4 (needs kernel G7 and G8): n accounts, REQ-002 as a sum over all accounts, proved by induction on n. Gate: the
  sum certificate accepted for variable n; a wrong total refused.
- B5 (needs the posting set in the framework): REQ-003, each transaction posted once. Gate: a duplicate post refused.
- B6: multi-currency (A-003). Only after B4.

### 8.6 Dependencies on the kernel and math
- B4 needs: G7 (instantiation, D-P14), G8 (induction on a measure), a sum lemma in packages/math (M layer).
- B5 needs: a set of posted ids in the state (framework extension in B2), and a membership fact. No new kernel rule
  if membership is an explicit array of ids (R6 cell facts).
- Business does not add kernel rules of its own. Any kernel rule it needs goes through section 4 of this plan.

### 8.7 Decisions to record (lead takes the simplest option unless the user objects)
- D-B8: business exit code 63 for contract failure, documented (8.4).
- D-B9: evidence table in `spec/evidence.md`, one row per REQ (8.2).
- D-B10: stale-certificate rule for assumptions (8.3).
