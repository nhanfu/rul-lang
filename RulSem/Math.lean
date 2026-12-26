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

theorem min_le_left : ∀ a b : Int, min a b ≤ a := sorry

theorem min_le_right : ∀ a b : Int, min a b ≤ b := sorry

theorem min_eq_left : ∀ a b : Int, a ≤ b → min a b = a := sorry

theorem min_eq_right : ∀ b a : Int, b ≤ a → min a b = b := sorry

theorem min_greatest : ∀ c a b : Int, c ≤ a → c ≤ b → c ≤ min a b := sorry

theorem min_only : ∀ r a b : Int, r = a ∨ b < a → r = b ∨ a < b → r = min a b := sorry

theorem max_ge_left : ∀ a b : Int, a ≤ max a b := sorry

theorem max_ge_right : ∀ b a : Int, b ≤ max a b := sorry

theorem max_eq_left : ∀ b a : Int, b ≤ a → max a b = a := sorry

theorem max_eq_right : ∀ a b : Int, a ≤ b → max a b = b := sorry

theorem max_least : ∀ a c b : Int, a ≤ c → b ≤ c → max a b ≤ c := sorry

theorem max_only : ∀ r a b : Int, r = a ∨ a < b → r = b ∨ b < a → r = max a b := sorry

theorem max_from_min : ∀ a b : Int, max a b = a + b - min a b := sorry

theorem pow2_zero : pow2 0 = 1 := sorry

theorem pow2_one : pow2 1 = 2 := sorry

theorem pow2_step : ∀ k : Int, 2 ≤ k → pow2 k = 2 * pow2 (k - 1) := sorry

theorem pow2_gt : ∀ k : Int, 0 ≤ k → k < pow2 k := sorry

theorem pow2_succ : ∀ k : Int, 0 ≤ k → pow2 (k + 1) = 2 * pow2 k := sorry

theorem pow2_mono : ∀ j k : Int, 0 ≤ j → j ≤ k → pow2 j ≤ pow2 k := sorry

theorem pow2_fits : ∀ k : Int, 0 ≤ k → k ≤ 62 → pow2 k ≤ 9223372036854775807 := sorry

theorem ilog2_nonneg : ∀ n : Int, 1 ≤ n → 0 ≤ ilog2 n := sorry

theorem ilog2_le_62 : ∀ n : Int, 1 ≤ n → n ≤ 9223372036854775807 → ilog2 n ≤ 62 := sorry

theorem pow2_ilog2_le : ∀ n : Int, 1 ≤ n → pow2 (ilog2 n) ≤ n := sorry

theorem lt_pow2_ilog2 : ∀ n : Int, 1 ≤ n → n < pow2 (ilog2 n + 1) := sorry

theorem le_ilog2 : ∀ n k : Int, 1 ≤ n → 0 ≤ k → pow2 k ≤ n → k ≤ ilog2 n := sorry

theorem ilog2_le : ∀ n k : Int, 1 ≤ n → 0 ≤ k → n < pow2 (k + 1) → ilog2 n ≤ k := sorry

theorem ilog2_mono : ∀ a b : Int, 1 ≤ a → a ≤ b → ilog2 a ≤ ilog2 b := sorry

theorem ilog2_half : ∀ n : Int, 2 ≤ n → ilog2 (n / 2) = ilog2 n - 1 := sorry

theorem ilog2_pow2 : ∀ k : Int, 0 ≤ k → ilog2 (pow2 k) = k := sorry

theorem ilog2_only : ∀ n r : Int, 1 ≤ n → 0 ≤ r → pow2 r ≤ n → n < pow2 (r + 1) → r = ilog2 n := sorry

end RulSem.Math
