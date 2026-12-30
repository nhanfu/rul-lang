import RulSem.Sound

/-!
# L1: the common frame of the soundness theorems

An obligation is `hyps => goal` over the integers. `D` is the trusted meaning of the declarations of
the file (`mono`, `app`, `cell`, `store` lines): the kernel checks their use and not their source
(D-M21, D-P26, D-P46). `dom` is the domain of a universal claim (`VAR >= 0` for the induction rules).

`Holds D dom o` says the obligation is true at every valuation that respects `D`, lies in `dom` and
satisfies the hyps. Each theorem of `RulSem.Kernel` has the form: the earlier obligations the rule
names hold, the kernel check of the rule passes, so the new obligation holds.

Forms are compared with `=` (the kernel compares canonical forms with `ob::lineq`): equal forms
evaluate equally, which is all the proofs use.
-/
namespace RulSem.K

open RulSem.R13

structure Ob where
  hyps : List Lin
  goal : Lin

def Sat (ρ : Val) (hs : List Lin) : Prop := ∀ h ∈ hs, 0 ≤ h.eval ρ

def Holds (D : Val → Prop) (dom : Val → Prop) (o : Ob) : Prop :=
  ∀ ρ, D ρ → dom ρ → Sat ρ o.hyps → 0 ≤ o.goal.eval ρ

def Top : Val → Prop := fun _ => True

@[simp] theorem Sat_nil (ρ : Val) : Sat ρ [] := by intro h hh; simp at hh

theorem Sat_mono {ρ : Val} {xs ys : List Lin} (h : ∀ x ∈ xs, x ∈ ys) (hy : Sat ρ ys) : Sat ρ xs :=
  fun x hx => hy x (h x hx)

theorem Sat_cons {ρ : Val} {x : Lin} {xs : List Lin} :
    Sat ρ (x :: xs) ↔ 0 ≤ x.eval ρ ∧ Sat ρ xs := by
  constructor
  · intro h; exact ⟨h x List.mem_cons_self, fun y hy => h y (List.mem_cons_of_mem _ hy)⟩
  · rintro ⟨h1, h2⟩ y hy
    rcases List.mem_cons.mp hy with rfl | hy
    · exact h1
    · exact h2 y hy

theorem Lin.eval_eq (ρ : Val) (f : Lin) : f.eval ρ = f.const + sumTerms ρ f.terms := rfl

/-- The sum `a + b` of two forms is not needed; `sumTerms` is additive over appended term lists. -/
theorem sumTerms_map_scale (ρ : Val) (c : Int) (ts : List (Int × Name)) :
    sumTerms ρ (ts.map fun t => (c * t.1, t.2)) = c * sumTerms ρ ts := by
  induction ts with
  | nil => simp [sumTerms]
  | cons t ts ih =>
    simp only [List.map_cons, sumTerms_cons] at ih ⊢
    rw [ih]; ring

end RulSem.K
