import RulSem
import Mathlib.Tactic.Ring
import Mathlib.Tactic.LinearCombination
import Mathlib.Algebra.Order.Ring.Int

/-!
# L1: soundness of the kernel rules

One section per rule of `rux-lang/selfhost/proof/oblig.rux`. So far: R13.

## R13 (the square of a linear form, D-P25)

`rule R13 K L` accepts an obligation when `K >= 0` and `goal - L * L - K` is identically zero,
after the kernel expands `L * L` over the declared monomials. The definitions below follow
`ob::r13`, `ob::mono_find` and `ob::xzero`. They are a hand transcription: nothing checks that the
Rux text and these definitions agree. The kernel computes in i64; here the coefficients are `Int`.
The kernel limits (|coefficient| <= 2^24, at most 8 terms) keep its sums far from overflow, and
that argument is not formalised.

The obligations are about integers. L0 is about i64 with wrap-around. `r13_l0_ge` joins the two
under the condition that the compared values are the exact integers, and `r13_wrap_counterexample`
shows that the condition cannot be dropped.
-/
namespace RulSem.R13

abbrev Name := Nat
/-- A value for every name of the obligation. -/
abbrev Val := Name → Int

/-- A linear form: `const + Σ coefficient * name`. -/
structure Lin where
  terms : List (Int × Name) := []
  const : Int := 0

def sumTerms (ρ : Val) (ts : List (Int × Name)) : Int := (ts.map fun t => t.1 * ρ t.2).sum

def Lin.eval (ρ : Val) (f : Lin) : Int := f.const + sumTerms ρ f.terms

/-- `mono sym a b`: the name `sym` stands for the product `a * b`. -/
structure Mono where
  sym : Name
  a : Name
  b : Name

/-- The meaning of the `mono` lines. The kernel does not check it (D-M21, D-M32, D-P26): it is the
generator's claim, and an assumption of the theorem. -/
def MonoHolds (ρ : Val) (ms : List Mono) : Prop := ∀ m ∈ ms, ρ m.sym = ρ m.a * ρ m.b

/-- `ob::mono_find`: the first monomial with the pair `{a, b}`, in either order. -/
def monoFind (ms : List Mono) (a b : Name) : Option Name :=
  (ms.find? fun m => (m.a == a && m.b == b) || (m.a == b && m.b == a)).map (·.sym)

/-- `2 * c * d * (n * m)` for each later term `(d, m)`. -/
def cross (ms : List Mono) (c : Int) (n : Name) : List (Int × Name) → Option (List (Int × Name))
  | [] => some []
  | (d, m) :: rest => do
    let s ← monoFind ms n m
    let tl ← cross ms c n rest
    pure ((2 * c * d, s) :: tl)

/-- The non-constant terms of `(c0 + Σ ts)^2`; `none` when a product is not declared. -/
def squareTerms (ms : List Mono) (c0 : Int) : List (Int × Name) → Option (List (Int × Name))
  | [] => some []
  | (c, n) :: rest => do
    let s ← monoFind ms n n
    let cr ← cross ms c n rest
    let tl ← squareTerms ms c0 rest
    pure ((c * c, s) :: (2 * c0 * c, n) :: cr ++ tl)

/-- The sum of the coefficients of `n`. -/
def coeff (ts : List (Int × Name)) (n : Name) : Int :=
  (ts.map fun t => if t.2 = n then t.1 else 0).sum

/-- `ob::xzero`: the constant is 0 and the accumulated coefficient of every touched name is 0. -/
def isZero (f : Lin) : Bool :=
  f.const == 0 && f.terms.all fun t => coeff f.terms t.2 == 0

def neg (ts : List (Int × Name)) : List (Int × Name) := ts.map fun t => (-t.1, t.2)

/-- `ob::r13`. The hypotheses of the obligation are not an argument: the rule does not read them. -/
def r13 (ms : List Mono) (K : Int) (L goal : Lin) : Bool :=
  decide (0 ≤ K) &&
  match squareTerms ms L.const L.terms with
  | none => false
  | some sq =>
    isZero { terms := goal.terms ++ neg sq, const := goal.const - L.const * L.const - K }

/-! ### The accumulator test is sound -/

@[simp] theorem sumTerms_nil (ρ : Val) : sumTerms ρ [] = 0 := rfl

@[simp] theorem sumTerms_cons (ρ : Val) (t : Int × Name) (ts : List (Int × Name)) :
    sumTerms ρ (t :: ts) = t.1 * ρ t.2 + sumTerms ρ ts := by
  simp [sumTerms]

@[simp] theorem sumTerms_append (ρ : Val) (a b : List (Int × Name)) :
    sumTerms ρ (a ++ b) = sumTerms ρ a + sumTerms ρ b := by
  simp [sumTerms]

theorem sumTerms_neg (ρ : Val) (ts : List (Int × Name)) : sumTerms ρ (neg ts) = -sumTerms ρ ts := by
  induction ts with
  | nil => rfl
  | cons t ts ih =>
    simp only [neg, List.map_cons, sumTerms_cons] at ih ⊢
    rw [ih, Int.neg_mul]; omega

/-- Taking out all terms of one name. -/
theorem sumTerms_split (ρ : Val) (n : Name) (ts : List (Int × Name)) :
    sumTerms ρ ts = coeff ts n * ρ n + sumTerms ρ (ts.filter fun t => t.2 != n) := by
  induction ts with
  | nil => simp [coeff]
  | cons t ts ih =>
    have hc : coeff (t :: ts) n = (if t.2 = n then t.1 else 0) + coeff ts n := by simp [coeff]
    rw [sumTerms_cons, hc, ih, Int.add_mul]
    by_cases h : t.2 = n
    · simp [h]; omega
    · simp [h]; omega

theorem coeff_filter (ts : List (Int × Name)) {n m : Name} (h : m ≠ n) :
    coeff (ts.filter fun t => t.2 != n) m = coeff ts m := by
  induction ts with
  | nil => rfl
  | cons t ts ih =>
    by_cases ht : t.2 = n
    · have htm : t.2 ≠ m := fun e => h (e ▸ ht)
      rw [List.filter_cons_of_neg (by simp [ht]), ih]
      simp [coeff, htm]
    · rw [List.filter_cons_of_pos (by simp [ht])]
      simp only [coeff, List.map_cons, List.sum_cons] at ih ⊢
      rw [ih]

/-- If every name has total coefficient 0, the terms sum to 0 under every valuation. -/
theorem sumTerms_eq_zero (ρ : Val) (ts : List (Int × Name))
    (h : ∀ t ∈ ts, coeff ts t.2 = 0) : sumTerms ρ ts = 0 := by
  induction hl : ts.length using Nat.strongRecOn generalizing ts with
  | ind len ih =>
    match ts, hl, h with
    | [], _, _ => rfl
    | t :: rest, hl, h =>
      rw [sumTerms_split ρ t.2, h t List.mem_cons_self, Int.zero_mul, Int.zero_add]
      refine ih _ ?_ _ ?_ rfl
      · rw [← hl, List.filter_cons_of_neg (by simp)]
        exact Nat.lt_succ_of_le (List.length_filter_le _ _)
      · intro u hu
        obtain ⟨hm, hne⟩ := List.mem_filter.mp hu
        rw [coeff_filter _ (by simpa using hne)]
        exact h u hm

theorem isZero_sound (ρ : Val) (f : Lin) (h : isZero f = true) : f.eval ρ = 0 := by
  simp only [isZero, Bool.and_eq_true, beq_iff_eq, List.all_eq_true] at h
  simp [Lin.eval, h.1, sumTerms_eq_zero ρ f.terms h.2]

/-! ### The expansion of the square is the square -/

theorem monoFind_sound {ρ : Val} {ms : List Mono} (hm : MonoHolds ρ ms) {a b s : Name}
    (h : monoFind ms a b = some s) : ρ s = ρ a * ρ b := by
  simp only [monoFind, Option.map_eq_some_iff] at h
  obtain ⟨m, hf, rfl⟩ := h
  have hp := List.find?_some hf
  simp only [Bool.or_eq_true, Bool.and_eq_true, beq_iff_eq] at hp
  rw [hm m (List.mem_of_find?_eq_some hf)]
  rcases hp with ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩
  · rfl
  · exact Int.mul_comm _ _

theorem cross_sound {ρ : Val} {ms : List Mono} (hm : MonoHolds ρ ms) (c : Int) (n : Name)
    (ts cr : List (Int × Name)) (h : cross ms c n ts = some cr) :
    sumTerms ρ cr = 2 * (c * ρ n) * sumTerms ρ ts := by
  induction ts generalizing cr with
  | nil => simp [cross] at h; subst h; simp
  | cons t rest ih =>
    obtain ⟨d, m⟩ := t
    simp only [cross, bind, pure, Option.bind_eq_some_iff, Option.some.injEq] at h
    obtain ⟨s, hs, tl, htl, rfl⟩ := h
    rw [sumTerms_cons, sumTerms_cons, ih tl htl, monoFind_sound hm hs]
    ring

theorem squareTerms_sound {ρ : Val} {ms : List Mono} (hm : MonoHolds ρ ms) (c0 : Int)
    (ts sq : List (Int × Name)) (h : squareTerms ms c0 ts = some sq) :
    sumTerms ρ sq = sumTerms ρ ts * sumTerms ρ ts + 2 * c0 * sumTerms ρ ts := by
  induction ts generalizing sq with
  | nil => simp [squareTerms] at h; subst h; simp
  | cons t rest ih =>
    obtain ⟨c, n⟩ := t
    simp only [squareTerms, bind, pure, Option.bind_eq_some_iff, Option.some.injEq] at h
    obtain ⟨s, hs, cr, hcr, tl, htl, rfl⟩ := h
    simp only [List.cons_append, sumTerms_cons, sumTerms_append]
    rw [cross_sound hm c n rest cr hcr, ih tl htl, monoFind_sound hm hs]
    ring

/-! ### The theorem -/

/-- What an accepted `rule R13 K L` says: `goal = L * L + K` at every valuation that respects the
`mono` lines. -/
theorem r13_identity {ρ : Val} {ms : List Mono} (hm : MonoHolds ρ ms) {K : Int} {L goal : Lin}
    (h : r13 ms K L goal = true) : 0 ≤ K ∧ goal.eval ρ = L.eval ρ * L.eval ρ + K := by
  unfold r13 at h
  rw [Bool.and_eq_true, decide_eq_true_eq] at h
  obtain ⟨hK, h⟩ := h
  refine ⟨hK, ?_⟩
  split at h
  · exact absurd h (by simp)
  · rename_i sq hsq
    have hz := isZero_sound ρ _ h
    simp only [Lin.eval, sumTerms_append, sumTerms_neg,
      squareTerms_sound hm L.const L.terms sq hsq] at hz ⊢
    linear_combination hz

/-- **Soundness of R13.** If the kernel accepts `rule R13 K L` for the goal `goal >= 0`, then
`goal >= 0` holds at every valuation that respects the `mono` lines and satisfies the hypotheses. -/
theorem r13_sound (ms : List Mono) (hyps : List Lin) (K : Int) (L goal : Lin)
    (h : r13 ms K L goal = true) (ρ : Val) (hm : MonoHolds ρ ms)
    (_ : ∀ f ∈ hyps, 0 ≤ f.eval ρ) : 0 ≤ goal.eval ρ := by
  obtain ⟨hK, e⟩ := r13_identity hm h
  rw [e]
  exact add_nonneg (mul_self_nonneg _) hK

/-! ### The link to L0 -/

/-- A comparison `a >= b` of an L0 program is true when its two operands evaluate to values whose
difference, as integers, is the goal of an accepted R13. The equation `hg` is the condition that
nothing wrapped on the way to `x` and `y`. -/
theorem r13_l0_ge (ms : List Mono) (hyps : List Lin) (K : Int) (L goal : Lin)
    (h : r13 ms K L goal = true) (ρ : Val) (hm : MonoHolds ρ ms) (hh : ∀ f ∈ hyps, 0 ≤ f.eval ρ)
    (cal : Call) (a b : Expr) (s t u : State) (x y : I64)
    (ha : eval cal a s = .ok x t) (hb : eval cal b t = .ok y u)
    (hg : goal.eval ρ = x.toInt - y.toInt) :
    eval cal (.bin .ge a b) s = .ok 1 u := by
  have hge := r13_sound ms hyps K L goal h ρ hm hh
  have c : BitVec.sle y x = true := by
    simp only [BitVec.sle, decide_eq_true_eq]; omega
  simp [eval, binop, ofBool, bind, pure, EStateM.bind, EStateM.pure, ha, hb, c]

/-- `fn sq(x) ensures x * x >= 0 { return 0 }` -/
def sqFn : Fn :=
  { params := ["x"]
    ensures_ := [.bin .ge (.bin .mul (.var "x") (.var "x")) (.lit 0)]
    body := [.ret (.lit 0)] }

/-- **The integer theorem does not carry over to i64.** R13 accepts `x * x >= 0` (name 0 is `x`,
name 1 is the monomial `x * x`), and the run-time check of that `ensures` fails in L0 at
`x = 3037000500`, where `x * x` wraps to a negative number. -/
theorem r13_wrap_counterexample :
    r13 [⟨1, 0, 0⟩] 0 { terms := [(1, 0)] } { terms := [(1, 1)] } = true ∧
    ∀ (cal : Call) (s : State), ∃ t, invoke cal sqFn [3037000500#64] s = .error (.exit 63) t := by
  exact ⟨by decide, fun _ _ => ⟨_, rfl⟩⟩

#print axioms r13_sound
#print axioms r13_l0_ge
#print axioms r13_wrap_counterexample

end RulSem.R13
