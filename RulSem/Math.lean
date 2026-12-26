import Mathlib.Algebra.Order.Ring.Int
import Mathlib.Tactic.Linarith
import Mathlib.Tactic.Ring

/-!
# The laws of the math library of Rux

The table is `selfhost/design/math-library.md` of the Rux repository. Each public theorem has the name and the statement
of one row of its section Laws; `selfhost/math/check_math.sh` there compares them. The functions are on integers of any
size. Outside the domain of the table (`ilog2 n` for `n < 1`, `pow2 k` for `k < 0`) the values here have no meaning in Rux.
-/
namespace RulSem.Math

def min (a b : Int) : Int := if a ≤ b then a else b

def max (a b : Int) : Int := if a ≤ b then b else a

def pow2 (k : Int) : Int := 2 ^ k.toNat

def ilog2 (n : Int) : Int := Nat.log2 n.toNat

private theorem ilog2_of {n : Int} {r : Nat} (h1 : (2 : Int) ^ r ≤ n) (h2 : n < 2 ^ (r + 1)) : ilog2 n = r := by
  have hn : 0 < n := lt_of_lt_of_le (by positivity) h1
  obtain ⟨m, rfl⟩ := Int.eq_ofNat_of_zero_le hn.le
  unfold ilog2
  have : Nat.log2 m = r := (Nat.log2_eq_iff (by omega)).2 ⟨by exact_mod_cast h1, by exact_mod_cast h2⟩
  simpa using this

theorem min_le_left : ∀ a b : Int, min a b ≤ a := by
  intro a b; unfold min; split <;> omega

theorem min_le_right : ∀ a b : Int, min a b ≤ b := by
  intro a b; unfold min; split <;> omega

theorem min_eq_left : ∀ a b : Int, a ≤ b → min a b = a := by
  intro a b h; unfold min; split <;> omega

theorem min_eq_right : ∀ b a : Int, b ≤ a → min a b = b := by
  intro b a h; unfold min; split <;> omega

theorem min_greatest : ∀ c a b : Int, c ≤ a → c ≤ b → c ≤ min a b := by
  intro c a b h1 h2; unfold min; split <;> omega

theorem min_only : ∀ r a b : Int, r = a ∨ b < a → r = b ∨ a < b → r = min a b := by
  intro r a b h1 h2; unfold min; split <;> omega

theorem max_ge_left : ∀ a b : Int, a ≤ max a b := by
  intro a b; unfold max; split <;> omega

theorem max_ge_right : ∀ b a : Int, b ≤ max a b := by
  intro b a; unfold max; split <;> omega

theorem max_eq_left : ∀ b a : Int, b ≤ a → max a b = a := by
  intro b a h; unfold max; split <;> omega

theorem max_eq_right : ∀ a b : Int, a ≤ b → max a b = b := by
  intro a b h; unfold max; split <;> omega

theorem max_least : ∀ a c b : Int, a ≤ c → b ≤ c → max a b ≤ c := by
  intro a c b h1 h2; unfold max; split <;> omega

theorem max_only : ∀ r a b : Int, r = a ∨ a < b → r = b ∨ b < a → r = max a b := by
  intro r a b h1 h2; unfold max; split <;> omega

theorem max_from_min : ∀ a b : Int, max a b = a + b - min a b := by
  intro a b; unfold max min; split <;> omega

theorem pow2_zero : pow2 0 = 1 := rfl

theorem pow2_one : pow2 1 = 2 := rfl

theorem pow2_step : ∀ k : Int, 2 ≤ k → pow2 k = 2 * pow2 (k - 1) := by
  intro k h
  unfold pow2
  rw [show k.toNat = (k - 1).toNat + 1 by omega, pow_succ]; ring

theorem pow2_gt : ∀ k : Int, 0 ≤ k → k < pow2 k := by
  intro k h
  obtain ⟨m, rfl⟩ := Int.eq_ofNat_of_zero_le h
  simp only [pow2, Int.toNat_natCast]
  exact_mod_cast Nat.lt_two_pow_self

theorem pow2_succ : ∀ k : Int, 0 ≤ k → pow2 (k + 1) = 2 * pow2 k := by
  intro k h
  unfold pow2
  rw [show (k + 1).toNat = k.toNat + 1 by omega, pow_succ]; ring

theorem pow2_mono : ∀ j k : Int, 0 ≤ j → j ≤ k → pow2 j ≤ pow2 k := by
  intro j k _ h
  exact pow_le_pow_right₀ (by norm_num) (Int.toNat_le_toNat h)

theorem pow2_fits : ∀ k : Int, 0 ≤ k → k ≤ 62 → pow2 k ≤ 9223372036854775807 := by
  intro k h1 h2
  exact (pow2_mono k 62 h1 h2).trans (by decide)

theorem ilog2_nonneg : ∀ n : Int, 1 ≤ n → 0 ≤ ilog2 n := by
  intro n _; exact Int.natCast_nonneg _

theorem pow2_ilog2_le : ∀ n : Int, 1 ≤ n → pow2 (ilog2 n) ≤ n := by
  intro n h
  obtain ⟨m, rfl⟩ := Int.eq_ofNat_of_zero_le (by omega : 0 ≤ n)
  simp only [pow2, ilog2, Int.toNat_natCast]
  exact_mod_cast Nat.log2_self_le (by omega)

theorem lt_pow2_ilog2 : ∀ n : Int, 1 ≤ n → n < pow2 (ilog2 n + 1) := by
  intro n h
  obtain ⟨m, rfl⟩ := Int.eq_ofNat_of_zero_le (by omega : 0 ≤ n)
  rw [pow2_succ _ (ilog2_nonneg _ h), mul_comm]
  simp only [pow2, ilog2, Int.toNat_natCast]
  have := @Nat.lt_log2_self m
  rw [pow_succ] at this
  exact_mod_cast this

theorem ilog2_only : ∀ n r : Int, 1 ≤ n → 0 ≤ r → pow2 r ≤ n → n < pow2 (r + 1) → r = ilog2 n := by
  intro n r _ h0 h1 h2
  obtain ⟨m, rfl⟩ := Int.eq_ofNat_of_zero_le h0
  rw [pow2_succ _ h0] at h2
  simp only [pow2, Int.toNat_natCast] at h1 h2
  exact (ilog2_of h1 (by rw [pow_succ]; linarith)).symm

private theorem lt_of_pow2_lt {j k : Int} (hk : 0 ≤ k) (h : pow2 j < pow2 k) : j < k := by
  by_contra hc
  exact absurd (pow2_mono k j hk (by omega)) (by omega)

theorem le_ilog2 : ∀ n k : Int, 1 ≤ n → 0 ≤ k → pow2 k ≤ n → k ≤ ilog2 n := by
  intro n k h1 _ h
  have h2 := ilog2_nonneg n h1
  have := lt_of_pow2_lt (by omega) (h.trans_lt (lt_pow2_ilog2 n h1))
  omega

theorem ilog2_le : ∀ n k : Int, 1 ≤ n → 0 ≤ k → n < pow2 (k + 1) → ilog2 n ≤ k := by
  intro n k h1 h0 h
  have := lt_of_pow2_lt (by omega) ((pow2_ilog2_le n h1).trans_lt h)
  omega

theorem ilog2_le_62 : ∀ n : Int, 1 ≤ n → n ≤ 9223372036854775807 → ilog2 n ≤ 62 := by
  intro n h1 h2
  exact ilog2_le n 62 h1 (by decide) (lt_of_le_of_lt h2 (by decide))

theorem ilog2_mono : ∀ a b : Int, 1 ≤ a → a ≤ b → ilog2 a ≤ ilog2 b := by
  intro a b h1 h2
  exact le_ilog2 b _ (by omega) (ilog2_nonneg a h1) ((pow2_ilog2_le a h1).trans h2)

theorem ilog2_half : ∀ n : Int, 2 ≤ n → ilog2 (n / 2) = ilog2 n - 1 := by
  intro n h
  have h1 := pow2_ilog2_le (n / 2) (by omega)
  have h2 := lt_pow2_ilog2 (n / 2) (by omega)
  have h0 := ilog2_nonneg (n / 2) (by omega)
  have h3 := ilog2_only n (ilog2 (n / 2) + 1) (by omega) (by omega)
    (by rw [pow2_succ _ h0]; omega) (by rw [pow2_succ _ (by omega)]; omega)
  omega

theorem ilog2_pow2 : ∀ k : Int, 0 ≤ k → ilog2 (pow2 k) = k := by
  intro k h
  have h1 := pow2_gt k h
  exact (ilog2_only _ k (by omega) h le_rfl (by rw [pow2_succ _ h]; omega)).symm

end RulSem.Math
