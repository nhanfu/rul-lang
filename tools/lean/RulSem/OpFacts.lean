import RulSem
import Mathlib.Tactic.Ring
import Mathlib.Algebra.Order.Ring.Abs
import Mathlib.Tactic.Linarith
import Mathlib.Tactic.NormNum

/-!
# L1: the operator facts of the generator (D-P78, D-P79)

The generator writes hyps tagged `ssa` about the result of an operator. The kernel does not check them (D-M17), so
each one is a theorem here, over the operators of the L0 semantics (`RulSem.binop`, 64-bit values, `toInt` is the
signed value). A premise of a theorem is an obligation the generator writes and the kernel checks before the fact.
A division that traps gives no value, so `divTraps a b = false` is a fact at every later point.
-/
namespace RulSem.Op

open RulSem

theorem no_trap {a b : I64} (h : divTraps a b = false) :
    b.toInt ≠ 0 ∧ (a ≠ BitVec.intMin 64 ∨ b ≠ -1#64) := by
  simp only [divTraps, Bool.or_eq_false_iff, Bool.and_eq_false_iff, beq_eq_false_iff_ne] at h
  refine ⟨fun hz => h.1 (BitVec.eq_of_toInt_eq (by simpa using hz)), h.2⟩

theorem div_toInt {a b : I64} (h : divTraps a b = false) :
    (a.sdiv b).toInt = a.toInt.tdiv b.toInt :=
  BitVec.toInt_sdiv_of_ne_or_ne a b (no_trap h).2

theorem rem_toInt (a b : I64) : (a.srem b).toInt = a.toInt.tmod b.toInt := BitVec.toInt_srem a b

/-- `x = y * q + r`: every dividend, every divisor. -/
theorem divmod_eq {a b : I64} (h : divTraps a b = false) :
    a.toInt = b.toInt * (a.sdiv b).toInt + (a.srem b).toInt := by
  rw [div_toInt h, rem_toInt]; exact (Int.mul_tdiv_add_tmod _ _).symm

/-- `y >= 1`: `-(y - 1) <= r <= y - 1`, every dividend. -/
theorem rem_abs {a b : I64} (hb : 1 ≤ b.toInt) :
    -(b.toInt - 1) ≤ (a.srem b).toInt ∧ (a.srem b).toInt ≤ b.toInt - 1 := by
  rw [rem_toInt]
  have h1 := Int.tmod_lt_of_pos a.toInt (by omega : 0 < b.toInt)
  have h2 := Int.tmod_lt_of_pos (-a.toInt) (by omega : 0 < b.toInt)
  rw [Int.neg_tmod] at h2
  omega

theorem tmod_le_self {x : Int} (y : Int) (hx : 0 ≤ x) : x.tmod y ≤ x := by
  obtain ⟨n, rfl⟩ := Int.eq_ofNat_of_zero_le hx
  rcases Int.natAbs_eq y with h | h <;> rw [h]
  · rw [← Int.ofNat_tmod]; exact_mod_cast Nat.mod_le _ _
  · rw [Int.tmod_neg, ← Int.ofNat_tmod]; exact_mod_cast Nat.mod_le _ _

/-- `x >= 0`: `0 <= r <= x`, every divisor. -/
theorem rem_nonneg {a : I64} (b : I64) (ha : 0 ≤ a.toInt) :
    0 ≤ (a.srem b).toInt ∧ (a.srem b).toInt ≤ a.toInt := by
  rw [rem_toInt]; exact ⟨Int.tmod_nonneg _ ha, tmod_le_self _ ha⟩

theorem tdiv_abs_le (x y : Int) : |x.tdiv y| ≤ |x| := by
  rw [Int.abs_eq_natAbs, Int.abs_eq_natAbs, Int.natAbs_tdiv]
  exact_mod_cast Nat.div_le_self _ _

/-- `|q| <= |x|`: `-x <= q <= x` for `x >= 0`, and a constant bound of `x` is one of `q`. -/
theorem div_abs {a b : I64} (h : divTraps a b = false) {m : Int} (h1 : -m ≤ a.toInt) (h2 : a.toInt ≤ m) :
    -m ≤ (a.sdiv b).toInt ∧ (a.sdiv b).toInt ≤ m := by
  rw [div_toInt h]
  exact abs_le.mp (le_trans (tdiv_abs_le _ _) (abs_le.mpr ⟨h1, h2⟩))

/-- `x >= 0` and `y >= 1`: `q >= 0`. -/
theorem div_nonneg {a b : I64} (h : divTraps a b = false) (ha : 0 ≤ a.toInt) (hb : 1 ≤ b.toInt) :
    0 ≤ (a.sdiv b).toInt := by
  rw [div_toInt h]; exact Int.tdiv_nonneg ha (by omega)

/-! ### Bit operators -/

theorem toNat_of_nonneg {a : I64} (h : 0 ≤ a.toInt) : (a.toNat : Int) = a.toInt := by
  rw [BitVec.toInt_eq_toNat_cond] at h ⊢
  have := a.isLt
  split <;> omega

theorem toInt_of_lt {a : I64} (h : a.toNat < 2 ^ 63) : a.toInt = a.toNat := by
  rw [BitVec.toInt_eq_toNat_cond]; split <;> omega

theorem toNat_lt {a : I64} (h : 0 ≤ a.toInt) : a.toNat < 2 ^ 63 := by
  rw [BitVec.toInt_eq_toNat_cond] at h
  have := a.isLt
  split at h <;> omega

/-- `y >= 0`: `0 <= x & y <= y`, every `x`. -/
theorem and_right (a : I64) {b : I64} (hb : 0 ≤ b.toInt) :
    0 ≤ (a &&& b).toInt ∧ (a &&& b).toInt ≤ b.toInt := by
  have h1 := toNat_lt hb
  have h2 : (a &&& b).toNat ≤ b.toNat := by rw [BitVec.toNat_and]; exact Nat.and_le_right
  rw [toInt_of_lt (by omega : (a &&& b).toNat < 2 ^ 63), ← toNat_of_nonneg hb]
  omega

theorem and_left {a : I64} (b : I64) (ha : 0 ≤ a.toInt) :
    0 ≤ (a &&& b).toInt ∧ (a &&& b).toInt ≤ a.toInt := by
  rw [BitVec.and_comm]; exact and_right b ha

/-- `x, y >= 0`: `x <= x | y`, `y <= x | y`, `x | y <= x + y`. -/
theorem or_bounds {a b : I64} (ha : 0 ≤ a.toInt) (hb : 0 ≤ b.toInt) :
    a.toInt ≤ (a ||| b).toInt ∧ b.toInt ≤ (a ||| b).toInt ∧ (a ||| b).toInt ≤ a.toInt + b.toInt := by
  have h1 := toNat_lt ha
  have h2 := toNat_lt hb
  have h3 : (a ||| b).toNat < 2 ^ 63 := by rw [BitVec.toNat_or]; exact Nat.or_lt_two_pow h1 h2
  rw [toInt_of_lt h3, ← toNat_of_nonneg ha, ← toNat_of_nonneg hb, BitVec.toNat_or]
  have h4 := Nat.left_le_or (n := a.toNat) (m := b.toNat)
  have h5 := Nat.right_le_or (n := a.toNat) (m := b.toNat)
  have h6 : a.toNat ||| b.toNat ≤ a.toNat + b.toNat := Nat.or_le_add
  omega

/-- `0 <= x, y <= 2^k - 1`: `x | y <= 2^k - 1`. -/
theorem or_pow {a b : I64} {k : Nat} (ha : 0 ≤ a.toInt) (hb : 0 ≤ b.toInt)
    (ha2 : a.toInt ≤ 2 ^ k - 1) (hb2 : b.toInt ≤ 2 ^ k - 1) : (a ||| b).toInt ≤ 2 ^ k - 1 := by
  have h1 := toNat_lt ha
  have h2 := toNat_lt hb
  have h3 : (a ||| b).toNat < 2 ^ 63 := by rw [BitVec.toNat_or]; exact Nat.or_lt_two_pow h1 h2
  rw [← toNat_of_nonneg ha] at ha2
  rw [← toNat_of_nonneg hb] at hb2
  have e : ((2 ^ k : Nat) : Int) = 2 ^ k := by push_cast; rfl
  have h4 : a.toNat ||| b.toNat < 2 ^ k := Nat.or_lt_two_pow (by omega) (by omega)
  rw [toInt_of_lt h3, BitVec.toNat_or]
  omega

theorem xor_le_or (x y : Nat) : x ^^^ y ≤ x ||| y := by
  apply Nat.le_of_testBit
  intro i h
  simp only [Nat.testBit_xor, Nat.testBit_or] at h ⊢
  cases hx : x.testBit i <;> cases hy : y.testBit i <;> simp_all

/-- `x, y >= 0`: `0 <= x ^ y <= x | y`, so the two upper bounds of `|` hold for `^`. -/
theorem xor_or {a b : I64} (ha : 0 ≤ a.toInt) (hb : 0 ≤ b.toInt) :
    0 ≤ (a ^^^ b).toInt ∧ (a ^^^ b).toInt ≤ (a ||| b).toInt := by
  have h1 := toNat_lt ha
  have h2 := toNat_lt hb
  have h3 : (a ||| b).toNat < 2 ^ 63 := by rw [BitVec.toNat_or]; exact Nat.or_lt_two_pow h1 h2
  have h4 : (a ^^^ b).toNat ≤ (a ||| b).toNat := by
    rw [BitVec.toNat_or, BitVec.toNat_xor]; exact xor_le_or _ _
  rw [toInt_of_lt h3, toInt_of_lt (by omega : (a ^^^ b).toNat < 2 ^ 63)]
  omega

theorem xor_bound {a b : I64} (ha : 0 ≤ a.toInt) (hb : 0 ≤ b.toInt) :
    0 ≤ (a ^^^ b).toInt ∧ (a ^^^ b).toInt ≤ a.toInt + b.toInt :=
  ⟨(xor_or ha hb).1, le_trans (xor_or ha hb).2 (or_bounds ha hb).2.2⟩

theorem xor_pow {a b : I64} {k : Nat} (ha : 0 ≤ a.toInt) (hb : 0 ≤ b.toInt)
    (ha2 : a.toInt ≤ 2 ^ k - 1) (hb2 : b.toInt ≤ 2 ^ k - 1) : (a ^^^ b).toInt ≤ 2 ^ k - 1 :=
  le_trans (xor_or ha hb).2 (or_pow ha hb ha2 hb2)

/-! ### Shifts -/

theorem shiftCount_of {b : I64} (h0 : 0 ≤ b.toInt) (h1 : b.toInt ≤ 63) :
    (shiftCount b : Int) = b.toInt := by
  have e := toNat_of_nonneg h0
  have h : b.toNat ≤ 63 := by omega
  have : shiftCount b = b.toNat := by
    simp only [shiftCount, BitVec.toNat_and]
    have : BitVec.toNat (63 : I64) = 2 ^ 6 - 1 := by decide
    rw [this, Nat.and_two_pow_sub_one_eq_mod]
    omega
  omega

/-- `|x| <= 2^24` and a count `n <= 24`: `x << n = x * 2^n`, no wrap. -/
theorem shl_exact {a : I64} {n : Nat} (hn : n ≤ 24) (h1 : -16777216 ≤ a.toInt) (h2 : a.toInt ≤ 16777216) :
    (a <<< n).toInt = a.toInt * 2 ^ n := by
  have hp : (2 : Int) ^ n ≤ 2 ^ 24 := pow_le_pow_right₀ (by norm_num) hn
  have hp0 : (0 : Int) < 2 ^ n := by positivity
  rw [BitVec.toInt_shiftLeft, Nat.shiftLeft_eq]
  have e : ((a.toNat * 2 ^ n : Nat) : Int).bmod (2 ^ 64) = (a.toInt * 2 ^ n).bmod (2 ^ 64) := by
    push_cast
    rw [BitVec.toInt_eq_toNat_bmod, Int.bmod_mul_bmod]
  rw [e]
  apply Int.bmod_eq_of_le <;> norm_num <;> nlinarith

/-- `0 <= x <= 2^24`, `0 <= y <= K <= 24`: `x <= x << y <= 2^K * x`. -/
theorem shl_var {a b : I64} {K : Nat} (hK : K ≤ 24) (h1 : 0 ≤ a.toInt) (h2 : a.toInt ≤ 16777216)
    (h3 : 0 ≤ b.toInt) (h4 : b.toInt ≤ K) :
    a.toInt ≤ (a <<< shiftCount b).toInt ∧ (a <<< shiftCount b).toInt ≤ 2 ^ K * a.toInt := by
  have hc := shiftCount_of h3 (by omega)
  have hcK : shiftCount b ≤ K := by omega
  rw [shl_exact (by omega) (by omega) h2]
  have hp : (2 : Int) ^ shiftCount b ≤ 2 ^ K := pow_le_pow_right₀ (by norm_num) hcK
  have hp1 : (1 : Int) ≤ 2 ^ shiftCount b := one_le_pow₀ (by norm_num)
  constructor <;> nlinarith

/-- `0 <= y <= 24`: `1 << y >= y + 1`. -/
theorem shl_one {b : I64} (h3 : 0 ≤ b.toInt) (h4 : b.toInt ≤ 24) :
    b.toInt + 1 ≤ ((1#64) <<< shiftCount b).toInt := by
  have hc := shiftCount_of h3 (by omega)
  have e1 : (1#64).toInt = 1 := by decide
  rw [shl_exact (by omega) (by rw [e1]; norm_num) (by rw [e1]; norm_num), e1, ← hc]
  have : shiftCount b + 1 ≤ 2 ^ shiftCount b := Nat.lt_two_pow_self
  have h5 : ((shiftCount b + 1 : Nat) : Int) ≤ ((2 ^ shiftCount b : Nat) : Int) := by exact_mod_cast this
  push_cast at h5
  linarith

theorem shr_toNat (a : I64) (n : Nat) : (a >>> n).toNat = a.toNat / 2 ^ n := by
  rw [BitVec.toNat_ushiftRight, Nat.shiftRight_eq_div_pow]

/-- `x >= 0`: `0 <= x >> y <= x`, every count. -/
theorem shr_nonneg {a : I64} (n : Nat) (ha : 0 ≤ a.toInt) :
    0 ≤ (a >>> n).toInt ∧ (a >>> n).toInt ≤ a.toInt := by
  have h1 := toNat_lt ha
  have h2 : (a >>> n).toNat ≤ a.toNat := by rw [shr_toNat]; exact Nat.div_le_self _ _
  rw [toInt_of_lt (by omega : (a >>> n).toNat < 2 ^ 63), ← toNat_of_nonneg ha]
  omega

/-- A literal count `1 <= n <= 63`: `0 <= x >> n <= 2^(64 - n) - 1`, every `x` (wrapped or not). -/
theorem shr_any (a : I64) {n : Nat} (h1 : 1 ≤ n) (h2 : n ≤ 63) :
    0 ≤ (a >>> n).toInt ∧ (a >>> n).toInt ≤ 2 ^ (64 - n) - 1 := by
  have hl : a.toNat / 2 ^ n < 2 ^ (64 - n) := by
    rw [Nat.div_lt_iff_lt_mul (by positivity), ← pow_add]
    have : 64 - n + n = 64 := by omega
    rw [this]; exact a.isLt
  have hle : (2 : Nat) ^ (64 - n) ≤ 2 ^ 63 := Nat.pow_le_pow_right (by norm_num) (by omega)
  have e : ((2 ^ (64 - n) : Nat) : Int) = 2 ^ (64 - n) := by push_cast; rfl
  rw [toInt_of_lt (by rw [shr_toNat]; omega), shr_toNat]
  have hz : ((a.toNat / 2 ^ n : Nat) : Int) < ((2 ^ (64 - n) : Nat) : Int) := by exact_mod_cast hl
  exact ⟨Int.natCast_nonneg _, by omega⟩

theorem sar_toInt (a : I64) (n : Nat) : (a.sshiftRight n).toInt = a.toInt / 2 ^ n := by
  rw [BitVec.toInt_sshiftRight, Int.shiftRight_eq_div_pow]; push_cast; rfl

/-- `x >>s n`: `x = 2^n * q + r` with `0 <= r <= 2^n - 1`, every `x`. -/
theorem sar_eq (a : I64) (n : Nat) :
    ∃ r : Int, a.toInt = 2 ^ n * (a.sshiftRight n).toInt + r ∧ 0 ≤ r ∧ r ≤ 2 ^ n - 1 := by
  have hp : (0 : Int) < 2 ^ n := by positivity
  refine ⟨a.toInt % 2 ^ n, ?_, Int.emod_nonneg _ (by omega), ?_⟩
  · rw [sar_toInt]; exact (Int.mul_ediv_add_emod _ _).symm
  · have := Int.emod_lt_of_pos a.toInt hp; omega

/-- `x >= 0`: the logical and the arithmetic shift agree. -/
theorem shr_eq_sar {a : I64} (n : Nat) (ha : 0 ≤ a.toInt) : (a >>> n).toInt = (a.sshiftRight n).toInt := by
  have h1 := toNat_lt ha
  have h2 : (a >>> n).toNat ≤ a.toNat := by rw [shr_toNat]; exact Nat.div_le_self _ _
  rw [toInt_of_lt (by omega : (a >>> n).toNat < 2 ^ 63), sar_toInt, shr_toNat, ← toNat_of_nonneg ha]
  push_cast; rfl

/-- `|x| <= 2^24`: `|x >>s n| <= 2^24`, every count. -/
theorem sar_abs {a : I64} (n : Nat) (h1 : -16777216 ≤ a.toInt) (h2 : a.toInt ≤ 16777216) :
    -16777216 ≤ (a.sshiftRight n).toInt ∧ (a.sshiftRight n).toInt ≤ 16777216 := by
  have hp : (1 : Int) ≤ 2 ^ n := one_le_pow₀ (by norm_num)
  rw [sar_toInt]
  constructor
  · rw [Int.le_ediv_iff_mul_le (by omega)]; nlinarith
  · apply Int.ediv_le_of_le_mul (by omega); nlinarith

/-! ### Wrap-around (D-P79) -/

theorem bmod_exact {z : Int} (h1 : -2 ^ 63 ≤ z) (h2 : z < 2 ^ 63) : z.bmod (2 ^ 64) = z := by
  apply Int.bmod_eq_of_le <;> norm_num at * <;> omega

/-- The value of a 64-bit word is between `-2^63` and `2^63 - 1`. -/
theorem word_range (v : I64) : -2 ^ 63 ≤ v.toInt ∧ v.toInt < 2 ^ 63 := by
  have h1 := BitVec.le_toInt v
  have h2 := BitVec.toInt_lt (x := v)
  norm_num at *; exact ⟨h1, h2⟩

/-- The integer result lies between two words (a constant or a program value): the operation does not wrap. -/
theorem add_exact {a b lo hi : I64} (h1 : lo.toInt ≤ a.toInt + b.toInt) (h2 : a.toInt + b.toInt ≤ hi.toInt) :
    (a + b).toInt = a.toInt + b.toInt := by
  rw [BitVec.toInt_add]
  exact bmod_exact (le_trans (word_range lo).1 h1) (lt_of_le_of_lt h2 (word_range hi).2)

theorem sub_exact {a b lo hi : I64} (h1 : lo.toInt ≤ a.toInt - b.toInt) (h2 : a.toInt - b.toInt ≤ hi.toInt) :
    (a - b).toInt = a.toInt - b.toInt := by
  rw [BitVec.toInt_sub]
  exact bmod_exact (le_trans (word_range lo).1 h1) (lt_of_le_of_lt h2 (word_range hi).2)

theorem mul_exact {a b lo hi : I64} (h1 : lo.toInt ≤ a.toInt * b.toInt) (h2 : a.toInt * b.toInt ≤ hi.toInt) :
    (a * b).toInt = a.toInt * b.toInt := by
  rw [BitVec.toInt_mul]
  exact bmod_exact (le_trans (word_range lo).1 h1) (lt_of_le_of_lt h2 (word_range hi).2)

/-- Bounds by powers of two: a sum of values within `2^m` and `2^n`, `m, n <= 61`, does not wrap. -/
theorem add_mag {a b : I64} {m : Nat} (hm : m ≤ 61) (ha : |a.toInt| ≤ 2 ^ m) (hb : |b.toInt| ≤ 2 ^ m) :
    (a + b).toInt = a.toInt + b.toInt ∧ |a.toInt + b.toInt| ≤ 2 ^ (m + 1) := by
  have hp : (2 : Int) ^ m ≤ 2 ^ 61 := pow_le_pow_right₀ (by norm_num) hm
  have ha' := abs_le.mp ha
  have hb' := abs_le.mp hb
  constructor
  · rw [BitVec.toInt_add]; apply bmod_exact <;> norm_num at * <;> omega
  · rw [pow_succ, abs_le]; constructor <;> linarith

theorem sub_mag {a b : I64} {m : Nat} (hm : m ≤ 61) (ha : |a.toInt| ≤ 2 ^ m) (hb : |b.toInt| ≤ 2 ^ m) :
    (a - b).toInt = a.toInt - b.toInt ∧ |a.toInt - b.toInt| ≤ 2 ^ (m + 1) := by
  have hp : (2 : Int) ^ m ≤ 2 ^ 61 := pow_le_pow_right₀ (by norm_num) hm
  have ha' := abs_le.mp ha
  have hb' := abs_le.mp hb
  constructor
  · rw [BitVec.toInt_sub]; apply bmod_exact <;> norm_num at * <;> omega
  · rw [pow_succ, abs_le]; constructor <;> linarith

theorem mul_mag {a b : I64} {m n : Nat} (hm : m + n ≤ 62) (ha : |a.toInt| ≤ 2 ^ m) (hb : |b.toInt| ≤ 2 ^ n) :
    (a * b).toInt = a.toInt * b.toInt ∧ |a.toInt * b.toInt| ≤ 2 ^ (m + n) := by
  have h : |a.toInt * b.toInt| ≤ 2 ^ (m + n) := by
    rw [abs_mul, pow_add]; exact mul_le_mul ha hb (abs_nonneg _) (by positivity)
  have hp : (2 : Int) ^ (m + n) ≤ 2 ^ 62 := pow_le_pow_right₀ (by norm_num) hm
  have h' := abs_le.mp h
  refine ⟨?_, h⟩
  rw [BitVec.toInt_mul]; apply bmod_exact <;> norm_num at * <;> omega

/-- Without the bounds the integer fact is false: `x + 1 > x` fails at `2^63 - 1`. -/
theorem add_wrap_counterexample :
    ((BitVec.intMax 64 : I64) + 1).toInt ≠ (BitVec.intMax 64 : I64).toInt + (1 : I64).toInt := by decide

/-- `0 - x` keeps the least value negative, so `|x| % 256` may be negative. -/
theorem neg_wrap_counterexample : ((0 : I64) - BitVec.intMin 64).toInt < 0 := by decide

/-- `a != b` with `a >= b` gives `a - b - 1 >= 0`. -/
theorem ne_ge {a b : Int} (h : a ≠ b) (hg : 0 ≤ a - b) : 0 ≤ a - b - 1 := by omega

/-- `<` of the semantics is `<` of the signed values. -/
theorem slt_iff (a b : I64) : a.slt b = true ↔ a.toInt < b.toInt := by simp [BitVec.slt]

/-- `|r| <= m` for a constant bound `m` of `|x|`, every divisor. -/
theorem rem_mag {a : I64} (b : I64) {m : Int} (h1 : -m ≤ a.toInt) (h2 : a.toInt ≤ m) :
    -m ≤ (a.srem b).toInt ∧ (a.srem b).toInt ≤ m := by
  rw [rem_toInt]
  have p := fun (x : Int) (hx : 0 ≤ x) => tmod_le_self b.toInt hx
  have q := fun (x : Int) (hx : 0 ≤ x) => Int.tmod_nonneg b.toInt hx
  rcases le_total 0 a.toInt with h | h
  · have := p _ h; have := q _ h; omega
  · have h' : 0 ≤ -a.toInt := by omega
    have h3 := p _ h'; have h4 := q _ h'
    rw [Int.neg_tmod] at h3 h4; omega

/-- A form with every coefficient divisible by the literal `d >= 1`: the quotient is exact, the remainder is 0. -/
theorem div_exact {x k d : Int} (hd : 1 ≤ d) (h : x = d * k) : x.tdiv d = k ∧ x.tmod d = 0 := by
  subst h
  exact ⟨Int.mul_tdiv_cancel_left _ (by omega), Int.mul_tmod_right _ _⟩

/-- The difference of two values that are not negative does not wrap. -/
theorem sub_nonneg_exact {a b : I64} (ha : 0 ≤ a.toInt) (hb : 0 ≤ b.toInt) :
    (a - b).toInt = a.toInt - b.toInt := by
  rw [BitVec.toInt_sub]
  have h1 := (word_range a).2
  have h2 := (word_range b).2
  exact bmod_exact (by omega) (by omega)

/-- The product of two values that are not negative is not negative. -/
theorem mul_sign {x y : Int} (hx : 0 ≤ x) (hy : 0 ≤ y) : 0 ≤ x * y := Int.mul_nonneg hx hy

#print axioms rem_mag
#print axioms div_exact
#print axioms sub_nonneg_exact
#print axioms divmod_eq
#print axioms or_pow
#print axioms xor_pow
#print axioms shl_var
#print axioms shr_any
#print axioms sar_eq
#print axioms add_exact
#print axioms mul_mag

end RulSem.Op
