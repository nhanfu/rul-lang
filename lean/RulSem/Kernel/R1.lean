import RulSem.Kernel.Core
import Mathlib.Tactic.Ring
import Mathlib.Tactic.Linarith
import Mathlib.Tactic.NormNum

/-!
## R1: linear arithmetic, Farkas with tightening (D-M3)

`ob::r1` tightens every atom (`ob::addatom`), weights it by a natural certificate coefficient, and
accepts when the weighted sum has no variable and a negative constant. The negated goal is the atom
`-goal - 1 >= 0`. Definitions follow `ob::addatom` and `ob::r1`; the transcription is by hand.
The kernel works in i64 and bounds its sums (header of `oblig.rux`); here the numbers are `Int`.
-/
namespace RulSem.K

open RulSem.R13

/-- The gcd of the absolute values of the coefficients, 0 for no term. -/
def gcdAll (ts : List (Int × Name)) : Nat :=
  (ts.map (·.1)).foldl (fun g x => Nat.gcd g x.natAbs) 0

/-- `d` of `ob::addatom`: the gcd, or 1 when there is no variable. -/
def dOf (ts : List (Int × Name)) : Int := if gcdAll ts = 0 then 1 else (gcdAll ts : Int)

/-- `ob::addatom` on the atom `f >= 0`: coefficients divided by `d`, the constant floored. -/
def tighten (f : Lin) : Lin :=
  { terms := f.terms.map fun t => (t.1 / dOf f.terms, t.2), const := f.const / dOf f.terms }

/-- The negated goal as an atom: `-goal - 1 >= 0`. -/
def negAtom (g : Lin) : Lin := { terms := neg g.terms, const := -g.const - 1 }

theorem foldl_gcd_dvd_init (l : List Int) (g : Nat) :
    l.foldl (fun g x => Nat.gcd g x.natAbs) g ∣ g := by
  induction l generalizing g with
  | nil => exact Nat.dvd_refl _
  | cons a l ih => exact Nat.dvd_trans (ih _) (Nat.gcd_dvd_left _ _)

theorem foldl_gcd_dvd (l : List Int) (g : Nat) :
    ∀ x ∈ l, l.foldl (fun g x => Nat.gcd g x.natAbs) g ∣ x.natAbs := by
  induction l generalizing g with
  | nil => intro x hx; simp at hx
  | cons a l ih =>
    intro x hx
    rcases List.mem_cons.mp hx with rfl | hx
    · exact Nat.dvd_trans (foldl_gcd_dvd_init l _) (Nat.gcd_dvd_right _ _)
    · exact ih _ x hx

theorem dOf_pos (ts : List (Int × Name)) : 0 < dOf ts := by
  unfold dOf; split
  · omega
  · rename_i h; omega

theorem dOf_dvd (ts : List (Int × Name)) : ∀ t ∈ ts, dOf ts ∣ t.1 := by
  intro t ht
  unfold dOf; split
  · exact Int.one_dvd _
  · have h := foldl_gcd_dvd (ts.map (·.1)) 0 t.1 (List.mem_map.mpr ⟨t, ht, rfl⟩)
    exact Int.natCast_dvd.mpr h

theorem sumTerms_div (ρ : Val) (d : Int) (ts : List (Int × Name)) (h : ∀ t ∈ ts, d ∣ t.1) :
    d * sumTerms ρ (ts.map fun t => (t.1 / d, t.2)) = sumTerms ρ ts := by
  induction ts with
  | nil => simp [sumTerms]
  | cons t ts ih =>
    simp only [List.map_cons, sumTerms_cons] at ih ⊢
    have h1 := ih (fun u hu => h u (List.mem_cons_of_mem _ hu))
    have h2 : d * (t.1 / d) = t.1 := Int.mul_ediv_cancel' (h t List.mem_cons_self)
    rw [Int.mul_add, h1, ← Int.mul_assoc, h2]

/-- Tightening keeps a true atom true. -/
theorem tighten_sound (ρ : Val) (f : Lin) (h : 0 ≤ f.eval ρ) : 0 ≤ (tighten f).eval ρ := by
  have hd := dOf_pos f.terms
  have hs := sumTerms_div ρ (dOf f.terms) f.terms (dOf_dvd f.terms)
  simp only [Lin.eval, tighten] at h ⊢
  set d := dOf f.terms
  set S := sumTerms ρ (f.terms.map fun t => (t.1 / d, t.2))
  have hk : f.const = d * (f.const / d) + f.const % d := (Int.mul_ediv_add_emod _ _).symm
  have hr0 : 0 ≤ f.const % d := Int.emod_nonneg _ (by omega)
  have hr1 : f.const % d < d := Int.emod_lt_of_pos _ hd
  by_contra hneg
  have : S + f.const / d ≤ -1 := by omega
  nlinarith

theorem negAtom_sound (ρ : Val) (g : Lin) (h : g.eval ρ < 0) : 0 ≤ (negAtom g).eval ρ := by
  simp only [Lin.eval, negAtom, sumTerms_neg] at h ⊢
  omega

def scale (c : Int) (ts : List (Int × Name)) : List (Int × Name) := ts.map fun t => (c * t.1, t.2)

/-- The terms of the weighted sum. -/
def combine : List Nat → List Lin → List (Int × Name)
  | c :: cs, a :: as => scale c a.terms ++ combine cs as
  | _, _ => []

/-- The constant of the weighted sum. -/
def konst : List Nat → List Lin → Int
  | c :: cs, a :: as => c * a.const + konst cs as
  | _, _ => 0

def weighted (ρ : Val) : List Nat → List Lin → Int
  | c :: cs, a :: as => c * a.eval ρ + weighted ρ cs as
  | _, _ => 0

theorem weighted_eq (ρ : Val) (cs : List Nat) (as : List Lin) :
    weighted ρ cs as = konst cs as + sumTerms ρ (combine cs as) := by
  induction cs generalizing as with
  | nil => cases as <;> simp [weighted, konst, combine]
  | cons c cs ih =>
    cases as with
    | nil => simp [weighted, konst, combine]
    | cons a as =>
      simp only [weighted, konst, combine, sumTerms_append, scale, sumTerms_map_scale, ih, Lin.eval]
      ring

theorem weighted_nonneg (ρ : Val) (cs : List Nat) (as : List Lin) (h : Sat ρ as) :
    0 ≤ weighted ρ cs as := by
  induction cs generalizing as with
  | nil => cases as <;> simp [weighted]
  | cons c cs ih =>
    cases as with
    | nil => simp [weighted]
    | cons a as =>
      rw [Sat_cons] at h
      simp only [weighted]
      exact Int.add_nonneg (Int.mul_nonneg (Int.natCast_nonneg c) h.1) (ih as h.2)

/-- `ob::r1`: the certificate has one coefficient per hyp and one for the negated goal; the sum has
no variable (every name touched has total coefficient 0) and a negative constant. -/
def r1 (hyps : List Lin) (goal : Lin) (cs : List Nat) : Bool :=
  let as := (hyps ++ [negAtom goal]).map tighten
  decide (cs.length = hyps.length + 1) &&
  decide (konst cs as < 0) &&
  (combine cs as).all fun t => coeff (combine cs as) t.2 == 0

theorem map_tighten_sat {ρ : Val} {hyps : List Lin} (h : Sat ρ hyps) : Sat ρ (hyps.map tighten) := by
  intro x hx
  obtain ⟨y, hy, rfl⟩ := List.mem_map.mp hx
  exact tighten_sound ρ y (h y hy)

/-- **Soundness of R1.** An accepted certificate shows the goal at every valuation that satisfies
the hyps. No assumption on `D`: the rule reads no declaration. -/
theorem r1_sound (hyps : List Lin) (goal : Lin) (cs : List Nat) (h : r1 hyps goal cs = true)
    (D dom : Val → Prop) : Holds D dom ⟨hyps, goal⟩ := by
  intro ρ _ _ hs
  simp only [r1, Bool.and_eq_true, decide_eq_true_eq, List.all_eq_true, beq_iff_eq] at h
  obtain ⟨⟨_, hk⟩, hz⟩ := h
  by_contra hneg
  have hg : goal.eval ρ < 0 := by
    have : ¬ 0 ≤ goal.eval ρ := hneg
    omega
  have hsat : Sat ρ ((hyps ++ [negAtom goal]).map tighten) := by
    apply map_tighten_sat
    intro x hx
    rcases List.mem_append.mp hx with hx | hx
    · exact hs x hx
    · rw [List.mem_singleton.mp hx]; exact negAtom_sound ρ goal hg
  have h1 := weighted_nonneg ρ cs _ hsat
  rw [weighted_eq, sumTerms_eq_zero ρ _ hz] at h1
  omega

#print axioms r1_sound

end RulSem.K
