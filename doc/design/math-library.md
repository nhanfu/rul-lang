# The math library of Rux

Four functions on whole numbers: `math::min`, `math::max`, `math::ilog2`, `math::pow2`. They are ordinary Rux functions that run. Their laws are theorems in Lean.
The two tables of this file are the only source of the names, the domains and the laws. `rux/math/check_math.sh` reads the tables and compares them with the
Rux contracts and with the Lean theorems.

| Part | Place |
|---|---|
| The tables | this file, sections Functions and Laws |
| The Rux library | `rux/math/math.rux` |
| The Lean theorems | `RulSem/Math.lean` of the repository `lean-proof` |
| The gate | `rux/math/check_math.sh`, which uses `rux/math/table.py` |
| The tests | `rux/math/tests` |

Use it from a program with the option `--lib=rux`:

```
use math.math

entry fn main() -> i64 {
  return math::ilog2(1000)
}
```

## Functions

| Function | Parameters | Domain | Largest value | Value | Other arguments |
|---|---|---|---|---|---|
| `math::min` | `a: i64, b: i64` | - | - | - | there are none |
| `math::max` | `a: i64, b: i64` | - | - | - | there are none |
| `math::ilog2` | `n: i64` | `1 <= n` | `n <= 9223372036854775807` | - | 0 and negative numbers are refused |
| `math::pow2` | `k: i64` | `0 <= k and k <= 62` | - | `pow2(k)` | negative numbers and numbers from 63 are refused |

- Domain: the `requires` of the function. An argument outside it gives no value. `rulc` refuses a program when the proof kernel cannot show that the argument is in the
  domain. A program built with `--no-kernel` stops with exit code 63 at the call.
- Largest value: a limit that the type gives, so the contract does not repeat it. `pow2` ends at 62 because 2 to the power 63 is not an `i64`.
- Value: what the result is equal to, when a contract can say it. A contract can name `pow2`, as the `spec fn power` of the library.

## Laws

In a statement `min`, `max`, `ilog2` and `pow2` are the mathematical functions on whole numbers of any size. `P and Q => R` means: if P and Q then R. `/` rounds down;
it is used only for positive numbers.

| Law | Function | Statement | Contract |
|---|---|---|---|
| `min_le_left` | `min` | `min(a, b) <= a` | yes |
| `min_le_right` | `min` | `min(a, b) <= b` | yes |
| `min_eq_left` | `min` | `a <= b => min(a, b) == a` | yes |
| `min_eq_right` | `min` | `b <= a => min(a, b) == b` | yes |
| `min_greatest` | `min` | `c <= a and c <= b => c <= min(a, b)` | no |
| `min_only` | `min` | `(r == a or b < a) and (r == b or a < b) => r == min(a, b)` | no |
| `max_ge_left` | `max` | `a <= max(a, b)` | yes |
| `max_ge_right` | `max` | `b <= max(a, b)` | yes |
| `max_eq_left` | `max` | `b <= a => max(a, b) == a` | yes |
| `max_eq_right` | `max` | `a <= b => max(a, b) == b` | yes |
| `max_least` | `max` | `a <= c and b <= c => max(a, b) <= c` | no |
| `max_only` | `max` | `(r == a or a < b) and (r == b or b < a) => r == max(a, b)` | no |
| `max_from_min` | `max` | `max(a, b) == a + b - min(a, b)` | no |
| `pow2_zero` | `pow2` | `pow2(0) == 1` | spec |
| `pow2_one` | `pow2` | `pow2(1) == 2` | spec |
| `pow2_step` | `pow2` | `2 <= k => pow2(k) == 2 * pow2(k - 1)` | spec |
| `pow2_gt` | `pow2` | `0 <= k => k < pow2(k)` | yes |
| `pow2_succ` | `pow2` | `0 <= k => pow2(k + 1) == 2 * pow2(k)` | no |
| `pow2_mono` | `pow2` | `0 <= j and j <= k => pow2(j) <= pow2(k)` | no |
| `pow2_fits` | `pow2` | `0 <= k and k <= 62 => pow2(k) <= 9223372036854775807` | no |
| `ilog2_nonneg` | `ilog2` | `1 <= n => 0 <= ilog2(n)` | yes |
| `ilog2_le_62` | `ilog2` | `1 <= n and n <= 9223372036854775807 => ilog2(n) <= 62` | yes |
| `pow2_ilog2_le` | `ilog2` | `1 <= n => pow2(ilog2(n)) <= n` | yes |
| `lt_pow2_ilog2` | `ilog2` | `1 <= n => n < pow2(ilog2(n) + 1)` | yes |
| `le_ilog2` | `ilog2` | `1 <= n and 0 <= k and pow2(k) <= n => k <= ilog2(n)` | no |
| `ilog2_le` | `ilog2` | `1 <= n and 0 <= k and n < pow2(k + 1) => ilog2(n) <= k` | no |
| `ilog2_mono` | `ilog2` | `1 <= a and a <= b => ilog2(a) <= ilog2(b)` | no |
| `ilog2_half` | `ilog2` | `2 <= n => ilog2(n / 2) == ilog2(n) - 1` | no |
| `ilog2_pow2` | `ilog2` | `0 <= k => ilog2(pow2(k)) == k` | no |
| `ilog2_only` | `ilog2` | `1 <= n and 0 <= r and pow2(r) <= n and n < pow2(r + 1) => r == ilog2(n)` | no |

Contract says where the law is, besides Lean:

- `yes`: an `ensures` of the Rux function. The call of the function is written `result`, `pow2` is written `power`, conditions of the domain are left out, and
  `P => R` is written `R || not P` with the comparison turned round, for example `result == a || b < a`.
- `spec`: a line of the `spec fn power` of the library.
- `no`: only in Lean. The law speaks about a second call or a second number, which a contract cannot do.

## What is proved and what is tested

The proof kernel accepts the whole module: every `ensures` holds for every argument of the domain, when the call returns. No part of a contract is only tested.

| Function | Proved by the kernel in the Rux body | Proved in Lean | Only tested |
|---|---|---|---|
| `min`, `max` | the 4 contract laws, for all pairs of `i64` | the 6 and 7 laws of the table | nothing |
| `ilog2` | the 4 contract laws, for 1 <= n <= 9223372036854775807 | the 10 laws of the table | that every call returns |
| `pow2` | `k < result` and `result == power(k)`, for 0 <= k <= 62 | the 7 laws of the table | that every call returns |

- "Every call returns": the bodies of `ilog2` and `pow2` hold guards that end the program with exit code 63, and loop bounds that end it with trap 70. The kernel does not
  prove that they are never reached. `powers.rux` calls `pow2` with all 63 arguments of its domain. It calls `ilog2` with 1, with the largest `i64`, and with each power of two,
  the number before it and the number after it; `range.rux` calls it with 1 to 1000000. The steps of `ilog2` depend only on the result, and all 63 results occur.
- The result of `min`, `max` and `ilog2` is the mathematical function: the contract gives the conditions of `min_only`, `max_only` and `ilog2_only`, and these Lean laws say
  that only one number meets them. For `pow2` the contract says it directly.
- The Lean theorems are about the mathematical functions. Nothing in Lean reads the Rux text. The link is the comparison of the contracts and the statements with the table, and
  the kernel, which proves the contracts of the text. The kernel, the generator of the obligations and the compiler are trusted for that part.
- The gate checks the Lean statements twice: as text, and by Lean itself, which must accept each theorem as a proof of the statement written from the table.

## Decisions

- D-ML1. The library is a module `math/math.rux` below `rux`, used with `--lib=rux`. Reason: the names `math::min` and so on need a file `math.rux`, and the work was limited
  to `rux/math`. Other choice: a directory below `stdlib`, which `rulc` finds without an option. Consequence example: without the option,
  `use math.math` gives "no file for this module".
- D-ML2. `P => R` with a call in R is written `R || not P` in a contract. Reason: Rux has no implication, and the generator proves a disjunction when the equality is on the left.
  Other choice: `result == a || result == b`, which the generator cannot prove at `return b`. Consequence example: `min_eq_left` is `result == a || b < a`.
- D-ML3. `power` is a `spec fn`, a form that Rux already has. The run-time function has another name, because one module cannot have two functions `pow2`.
  Consequence example: a caller writes `ensures math::power(result) <= n` and `math::pow2(k)` in its body.
- D-ML4. An argument outside the domain is refused, never answered. Reason: `ilog2(0)` has no value, and a returned 0 looks like the answer for 1. Other choice: 0 for n < 1,
  as in B.1 of `crosskernel-and-cost.md` for the hidden function of proofs. Consequence example: `math::ilog2(0)` does not compile.
- D-ML5. `pow2` and `ilog2` double in a loop, at most 61 times. Reason: the kernel then proves the exact laws. Other choice: `1 << k` in one step; the generator knows a shift
  only up to 24, so the contract could not say what the result is. Consequence example: `pow2(62)` costs 61 rounds.
- D-ML6. The bodies hold guards for cases that do not occur (`stop`). Reason: the kernel cannot bound 2 to the power k by a number above 2^24, so it needs the fact as a guard.
  Exit code 63 is the code of a broken contract. Consequence example: a wrong change of `pow2` that passes the limit stops the program and gives no wrong number.
- D-ML7. The loops double with `p = p + p` and hold one copy of the power. Until O1 (2026-12-28) a second copy `q` and an inner loop that never ran were needed, because the
  search for a certificate of the doubling rule took a factor 2 only with at most 9 facts in scope. Consequence example: the invariant of `pow2` is
  `i < p && p == power(i) && 1 <= i`.
- D-ML8. Tables use `and`, `or` and `=>`, because `|` ends a cell. Consequence example: `min_only` in the table and `min_only` in Lean look different, and `table.py` translates.

## Needs of the proof tools, found here

State after item O1 of `chore-plan.md` (2026-12-28). The proof kernel `rux/proof/oblig.rux` is unchanged: every rule is one it had.

1. DONE. The generator should take small factors for rule R9 with more than 9 facts. `ob_cert9` now asks the simplex of D-P21 when the search over small factors finds nothing,
   for up to 13 facts; the kernel repeats the sum with the coefficients. Tests: `ok_r9_many`, `bad_r9_many`, `accept/r9_many`, `mutants/r9_many_*` in `rux/tests/proof`.
2. DONE. `power(k)` in an `ensures`, with k a parameter, was an unknown value at the call. Now the argument of the call is put in first, as for a region index (D-P54), so a caller
   of `pow2(k)` knows `result == power(k)`; the same holds for a goal of a `requires`. A callee that assigns `k` still gives no fact. Tests: `ok_ens_spec`, `bad_ens_spec`,
   `bad_ens_spec_late`, `bad_ens_spec_old`, `bad_req_spec`; `above` in `rux/math/tests/caller.rux`.
3. DONE for the ensures of a call. `result == a || b < a` is not one linear fact, so the generator keeps it beside the facts (`dj_note` and `dj_try` in `rux/rx/obc_b.rux`). A goal
   that the facts do not show is written once with the rows of the left side and once with the rows of the right side. Both together are the goal under the disjunction, the same
   form as `ob_ens_or` and the paths of an `if` (D-P100). So from `0 <= a` and `0 <= b` a caller of `min(a, b)` proves `0 <= result`. Limits: at most 4 disjunctions for one goal
   and 2 comparisons on each side; the callee needs one more ensures about `result`, such as `result <= a`, because the disjunction is dropped when that fact goes out of scope;
   a goal that needs rule R9 in one of the cases, and an index under `# proof_index`, do not use it; a `||` in the function's own `requires`, in an invariant or in a guard
   still gives no fact. In the list of assumptions that the kernel prints, the rows of a case stand as `assume ens` lines without the word "case".
   Tests: `ok_ens_or`, `bad_ens_or`, `bad_ens_or_scope`, `bad_ens_or_old`; the generator mutants `op-orcase` (one case left out) and `op-orscope` (scope not checked) in
   `rux/check_proof.sh`; `rux/math/tests/laws.rux`.
4. PARTLY (the names are separate now), the rest is open. The laws with `no` in the column Contract speak about a second number or a second call. Measured on 2026-12-28:

   | Laws | A program that calls the library | A program without the library that names `imath::min`, `imath::ilog2`, `imath::pow2` in its contracts |
   |---|---|---|
   | `min_greatest`, `min_only` (with `r <= a`, `r <= b`, `a <= r`), `max_least`, `max_from_min` | proved from the ensures (need 3), `rux/math/tests/laws.rux` | `min_greatest` tried: proved |
   | `pow2_succ` | proved for k <= 20 with a guard (need 2), `laws.rux` | not tried |
   | `le_ilog2` | not provable | proved |
   | `pow2_mono`, `ilog2_le`, `ilog2_mono`, `ilog2_pow2` | not provable | refused: the generator finds no certificate |
   | `pow2_fits`, `ilog2_half`, `ilog2_only`, `max_only` | not tried | not tried |

   The hidden functions of the proofs (B.1 of `crosskernel-and-cost.md`) had the names of this library, so a program with `use math.math` could not name them in a contract. DONE on
   2026-12-28 (option (a) of the three that stood here: the two sides get different names): the hidden side is `imath::min`, `imath::max`, `imath::ilog2`, `imath::pow2` in
   `requires`, `ensures`, `invariant`, `cost` and `iterations`; this library keeps `math::`, so no program that calls it changes. A contract that used the hidden names must be
   rewritten with `imath::`; the old name gives "a contract or a pure fn may call only a pure fn, not `math::min`". Nothing in the certificate, the kernel or Lean changed. Measured
   with `rux/math/tests/contract.rux`: a function that returns `math::min(a, b)` or `math::max(a, b)` proves `ensures result == imath::min(a, b)` or `imath::max(a, b)`. Not proved:
   a nested term such as `result <= imath::min(imath::max(x, 0), n)`; the library's own contracts do not name the hidden functions, because the tables of this file and the Lean
   statements are compared with them word for word.

   The laws about growth need a new producer in the generator (an induction over k), or new laws of the kernel (B.2.2), which is a change of the trusted part.

## The gate

`sh rux/math/check_math.sh` runs three parts at the same time. `LEAN_PROOF` gives another place of the Lean repository; without that repository the gate fails.

| Part | Checks |
|---|---|
| table | names, parameters, `requires`, `ensures`, `spec fn power` and all Lean statements are those of the tables, with nothing more and nothing less |
| lean | the build, each theorem against the statement written from the table, no open proof, only the axioms `propext`, `Classical.choice` and `Quot.sound` |
| tests | 6 programs with results compared to Python; 4 programs refused, and exit code 63 without the kernel; 34 wrong bodies or contracts refused by the kernel (`mutants.txt`); 16 changes of the table, the library or the Lean file noticed by the part table (`drift.txt`) |

Seen red: before the library existed (all parts), and with `min(a, b) < a` in the row `min_le_left` (all parts).
