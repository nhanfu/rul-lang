import RulSem.Kernel.R10

/-!
## K-5: the product of a substitution leaves i64 (D-P78)

`ob::xprod` adds `c * p * q` to the exact sum of rules R2 and R12, with `c` a coefficient of the form and `p`, `q`
coefficients of the substituted form, each at most `2^24`. The product is at most `2^72`, so it can wrap to 0 in i64 and
a false goal is accepted (`mutants/r12_wrap`). The model of `R10.lean` computes in `Int` and refuses that file. The fix refuses `|c * p| > 2^28`;
then each summand is at most `2^52`, and a sum of at most 2047 of them (below `TOUCHN`) stays in i64, so the i64 sum is the
integer sum of the model.
-/
namespace RulSem.K

/-! With 15 terms in a form (D-P82) an R9 certificate touches at most `69 * 15 = 1035` names, and `ob::xadd_sig` stops above
900 names and adds at most 256 more for one monomial: both are below `TOUCHN = 2048`. -/
example : 69 * 15 < 2048 ∧ 900 + 16 * 16 < 2048 := by decide

open RulSem.R13

/-- The value the unfixed kernel computed for the monomial of `mutants/r12_wrap`: 0, not `-2^64`. -/
theorem xprod_wrap_counterexample :
    ((-65536 : BitVec 64) * 16777216 * 16777216).toInt = 0 ∧ (-65536 : Int) * 16777216 * 16777216 ≠ 0 := by
  constructor <;> decide

/-- The goal that was accepted is false at `j = 1`, `i = 2^24`. -/
theorem r12_wrap_false :
    let ms : List Mono := [⟨0, 1, 1⟩, ⟨2, 3, 3⟩]
    let o : Ob := ⟨[⟨[(1, 1), (-16777216, 3)], 0⟩, ⟨[(-1, 1), (16777216, 3)], 0⟩], ⟨[(-65536, 0)], 0⟩⟩
    ¬ Holds (fun ρ => MonoHolds ρ ms) Top o := by
  intro ms o h
  let ρ : Val := fun n => if n = 0 then 281474976710656 else if n = 1 then 16777216 else 1
  have := h ρ (by intro m hm; simp only [ms, List.mem_cons, List.not_mem_nil, or_false] at hm; rcases hm with rfl | rfl <;> decide)
    trivial (by intro x hx; simp only [o, List.mem_cons, List.not_mem_nil, or_false] at hx; rcases hx with rfl | rfl <;> decide)
  revert this; decide

/-- The exact sum of the products `cp * q`. -/
def sumProd : List (Int × Int) → Int
  | [] => 0
  | x :: r => x.1 * x.2 + sumProd r

theorem sumProd_le (l : List (Int × Int)) (h : ∀ x ∈ l, x.1.natAbs ≤ 2 ^ 28 ∧ x.2.natAbs ≤ 2 ^ 24) :
    (sumProd l).natAbs ≤ l.length * (2 ^ 28 * 2 ^ 24) := by
  induction l with
  | nil => simp [sumProd]
  | cons x r ih =>
    have h1 := h x List.mem_cons_self
    have h2 := ih fun y hy => h y (List.mem_cons_of_mem _ hy)
    have h3 : (x.1 * x.2).natAbs ≤ 2 ^ 28 * 2 ^ 24 := by
      rw [Int.natAbs_mul]; exact Nat.mul_le_mul h1.1 h1.2
    have h4 := Int.natAbs_add_le (x.1 * x.2) (sumProd r)
    rw [sumProd, List.length_cons, Nat.add_mul, Nat.one_mul]
    exact le_trans h4 (by rw [Nat.add_comm]; exact Nat.add_le_add h2 h3)

/-- A sum of at most 2047 summands `cp * q` with `|cp| <= 2^28` and `|q| <= 2^24` stays in i64. -/
theorem xprod_fits (l : List (Int × Int)) (h : ∀ x ∈ l, x.1.natAbs ≤ 2 ^ 28 ∧ x.2.natAbs ≤ 2 ^ 24)
    (hl : l.length ≤ 2047) : (sumProd l).natAbs < 2 ^ 63 :=
  lt_of_le_of_lt (le_trans (sumProd_le l h) (Nat.mul_le_mul_right _ hl)) (by norm_num)

#print axioms r12_wrap_false
#print axioms xprod_fits

end RulSem.K
