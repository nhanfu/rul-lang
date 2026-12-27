import RulSem.Kernel.Induct

/-!
## R9: unfolding of a spec function (D-M28, D-M35, D-P37, D-P38)

`spec NAME C1 C2 C0 V0 V1` declares `F(0) = V0`, `F(1) = V1`, `F(n) = C1 F(n-1) + C2 F(n-2) + C0`. An
`app NAME F LIN` line says the name is `F(LIN)`. The three kinds of R9 are R1 over the hyps, derived
facts of the apps, and the negated goal. The facts come from the spec, not from a hyp, so they are the
trusted meaning `AppHolds`. The kernel checks only that the facts it adds are the right ones; the
theorem says the right ones are true.

The recurrence needs `F` at an index that is not a natural number to be irrelevant: `F x = 0` for
`x < 0` here. The kernel never uses a spec value at a negative argument (the recurrence rule needs
`LC >= 0` as a hyp, the base rule reads constants from 0 to 1024).
-/
namespace RulSem.K

open RulSem.R13

structure Spec where
  c1 : Int
  c2 : Int
  c0 : Int
  v0 : Int
  v1 : Int

def Spec.nat (s : Spec) : Nat → Int
  | 0 => s.v0
  | 1 => s.v1
  | n + 2 => s.c1 * Spec.nat s (n + 1) + s.c2 * Spec.nat s n + s.c0

def Spec.val (s : Spec) (x : Int) : Int := if x < 0 then 0 else s.nat x.toNat

structure App where
  sym : Name
  spec : Spec
  arg : Lin

def AppHolds (ρ : Val) (apps : List App) : Prop := ∀ a ∈ apps, ρ a.sym = a.spec.val (a.arg.eval ρ)

theorem Spec.val_rec (s : Spec) (x : Int) (hx : 0 ≤ x) :
    s.val (x + 2) = s.c1 * s.val (x + 1) + s.c2 * s.val x + s.c0 := by
  have h1 : (x + 2).toNat = x.toNat + 2 := by omega
  have h2 : (x + 1).toNat = x.toNat + 1 := by omega
  simp only [Spec.val, if_neg (by omega : ¬ (x + 2 < 0)), if_neg (by omega : ¬ (x + 1 < 0)),
    if_neg (by omega : ¬ (x < 0)), h1, h2, Spec.nat]

/-- R1 over the hyps and some derived facts that are true under `D`. -/
theorem r9_facts_sound (D : Val → Prop) (o : Ob) (facts : List Lin) (cs : List Nat)
    (hf : ∀ ρ, D ρ → Sat ρ o.hyps → Sat ρ facts)
    (h : r1 (o.hyps ++ facts) o.goal cs = true) : Holds D Top o := by
  intro ρ hρ _ hs
  have hall : Sat ρ (o.hyps ++ facts) := by
    intro x hx
    rcases List.mem_append.mp hx with hx | hx
    · exact hs x hx
    · exact hf ρ hρ hs x hx
  exact r1_sound (o.hyps ++ facts) o.goal cs h D Top ρ hρ trivial hall

def appOf (apps : List App) (n : Name) : Option App := apps.find? (·.sym == n)

/-- The two facts `A - V >= 0` and `V - A >= 0` of an app with a constant argument. -/
def baseFacts (apps : List App) (goal : Lin) : List Lin :=
  goal.terms.flatMap fun t =>
    match appOf apps t.2 with
    | some a =>
      if a.arg.terms = [] then
        [{ terms := [(1, t.2)], const := -(a.spec.val a.arg.const) },
         { terms := [(-1, t.2)], const := a.spec.val a.arg.const }]
      else []
    | none => []

theorem appOf_holds {ρ : Val} {apps : List App} (h : AppHolds ρ apps) {n : Name} {a : App}
    (ha : appOf apps n = some a) : ρ n = a.spec.val (a.arg.eval ρ) := by
  have hs : a.sym = n := by simpa using List.find?_some ha
  rw [← hs]; exact h a (List.mem_of_find?_eq_some ha)

theorem baseFacts_true {ρ : Val} {apps : List App} (h : AppHolds ρ apps) (goal : Lin) :
    Sat ρ (baseFacts apps goal) := by
  intro f hf
  simp only [baseFacts, List.mem_flatMap] at hf
  obtain ⟨t, _, hf⟩ := hf
  cases ha : appOf apps t.2 with
  | none => simp [ha] at hf
  | some a =>
    simp only [ha] at hf
    by_cases hc : a.arg.terms = []
    · rw [if_pos hc] at hf
      have hv := appOf_holds h ha
      have he : a.arg.eval ρ = a.arg.const := by simp [Lin.eval, hc, sumTerms]
      rw [he] at hv
      simp only [List.mem_cons, List.mem_singleton, List.not_mem_nil, or_false] at hf
      rcases hf with rfl | rfl <;> simp [Lin.eval, sumTerms, hv]
    · rw [if_neg hc] at hf; simp at hf

/-- **Soundness of R9, base kind.** -/
theorem r9_base_sound (D : Val → Prop) (apps : List App) (hD : ∀ ρ, D ρ → AppHolds ρ apps)
    (o : Ob) (cs : List Nat) (h : r1 (o.hyps ++ baseFacts apps o.goal) o.goal cs = true) :
    Holds D Top o :=
  r9_facts_sound D o _ cs (fun ρ hρ _ => baseFacts_true (hD ρ hρ) o.goal) h

/-- The check of the congruence kind: `A = F(LA)`, `B = F(LB)`, hyps `I` and `J` are `X` and `-X`,
`LA - LB - X` is identically zero. -/
def R9CongCheck (o : Ob) (a b : App) (i j : Nat) : Prop :=
  a.spec = b.spec ∧ ∃ x y, o.hyps[i]? = some x ∧ o.hyps[j]? = some y ∧
    isZero { terms := x.terms ++ y.terms, const := x.const + y.const } = true ∧
    isZero { terms := a.arg.terms ++ neg b.arg.terms ++ neg x.terms,
             const := a.arg.const - b.arg.const - x.const } = true

def congFacts (a b : App) : List Lin :=
  [{ terms := [(1, a.sym), (-1, b.sym)], const := 0 }, { terms := [(-1, a.sym), (1, b.sym)], const := 0 }]

/-- The two further facts when `LB` is a constant: `B - V >= 0` and `V - B >= 0`. -/
def congConst (b : App) : List Lin :=
  if b.arg.terms = [] then
    [{ terms := [(1, b.sym)], const := -(b.spec.val b.arg.const) },
     { terms := [(-1, b.sym)], const := b.spec.val b.arg.const }]
  else []

theorem r9_cong_sound (D : Val → Prop) (apps : List App) (hD : ∀ ρ, D ρ → AppHolds ρ apps)
    (o : Ob) (a b : App) (i j : Nat) (ha : a ∈ apps) (hb : b ∈ apps) (hc : R9CongCheck o a b i j)
    (cs : List Nat) (h : r1 (o.hyps ++ (congFacts a b ++ congConst b)) o.goal cs = true) :
    Holds D Top o := by
  obtain ⟨hspec, x, y, hx, hy, hz, hl⟩ := hc
  refine r9_facts_sound D o _ cs (fun ρ hρ hs => ?_) h
  have hap := hD ρ hρ
  have hx0 : x.eval ρ = 0 :=
    X_zero (hs x (List.mem_of_getElem? hx)) (hs y (List.mem_of_getElem? hy)) hz
  have hle := isZero_sound ρ _ hl
  simp only [Lin.eval, sumTerms_append, sumTerms_neg] at hle hx0
  have hab : a.arg.eval ρ = b.arg.eval ρ := by simp only [Lin.eval]; omega
  have hA := hap a ha
  have hB := hap b hb
  rw [hab, hspec] at hA
  have hAB : ρ a.sym = ρ b.sym := by rw [hA, hB]
  intro f hf
  rcases List.mem_append.mp hf with hf | hf
  · simp only [congFacts, List.mem_cons, List.mem_singleton, List.not_mem_nil, or_false] at hf
    rcases hf with rfl | rfl <;> simp [Lin.eval, sumTerms, hAB]
  · simp only [congConst] at hf
    split at hf
    · rename_i hc
      have he : b.arg.eval ρ = b.arg.const := by simp [Lin.eval, hc, sumTerms]
      rw [he] at hB
      simp only [List.mem_cons, List.mem_singleton, List.not_mem_nil, or_false] at hf
      rcases hf with rfl | rfl <;> simp [Lin.eval, sumTerms, hB]
    · simp at hf

/-- The check of the recurrence kind: `LA = LB + 1 = LC + 2` and `LC >= 0` is a hyp. -/
def R9RecCheck (o : Ob) (a b c : App) : Prop :=
  a.spec = b.spec ∧ a.spec = c.spec ∧
  isZero { terms := a.arg.terms ++ neg b.arg.terms, const := a.arg.const - b.arg.const - 1 } = true ∧
  isZero { terms := a.arg.terms ++ neg c.arg.terms, const := a.arg.const - c.arg.const - 2 } = true ∧
  c.arg ∈ o.hyps

def recFacts (a b c : App) : List Lin :=
  let s := a.spec
  [{ terms := (1, a.sym) :: ((if s.c1 ≠ 0 then [(-s.c1, b.sym)] else []) ++
      (if s.c2 ≠ 0 then [(-s.c2, c.sym)] else [])), const := -s.c0 },
   { terms := (-1, a.sym) :: ((if s.c1 ≠ 0 then [(s.c1, b.sym)] else []) ++
      (if s.c2 ≠ 0 then [(s.c2, c.sym)] else [])), const := s.c0 }]

theorem r9_rec_sound (D : Val → Prop) (apps : List App) (hD : ∀ ρ, D ρ → AppHolds ρ apps)
    (o : Ob) (a b c : App) (ha : a ∈ apps) (hb : b ∈ apps) (hc' : c ∈ apps) (hc : R9RecCheck o a b c)
    (cs : List Nat) (h : r1 (o.hyps ++ recFacts a b c) o.goal cs = true) : Holds D Top o := by
  obtain ⟨hsb, hsc, hz1, hz2, hlc⟩ := hc
  refine r9_facts_sound D o _ cs (fun ρ hρ hs => ?_) h
  have hap := hD ρ hρ
  have e1 := isZero_sound ρ _ hz1
  have e2 := isZero_sound ρ _ hz2
  simp only [Lin.eval, sumTerms_append, sumTerms_neg] at e1 e2
  have hc0 : 0 ≤ c.arg.eval ρ := hs _ hlc
  have hA := hap a ha
  have hB := hap b hb
  have hC := hap c hc'
  have hlb : a.arg.eval ρ = b.arg.eval ρ + 1 := by simp only [Lin.eval]; omega
  have hlc2 : a.arg.eval ρ = c.arg.eval ρ + 2 := by simp only [Lin.eval]; omega
  have hr := Spec.val_rec a.spec (c.arg.eval ρ) hc0
  rw [hlc2, hr] at hA
  rw [← hsb] at hB
  rw [← hsc] at hC
  have hb1 : b.arg.eval ρ = c.arg.eval ρ + 1 := by omega
  rw [hb1] at hB
  have key : ρ a.sym = a.spec.c1 * ρ b.sym + a.spec.c2 * ρ c.sym + a.spec.c0 := by
    rw [hA, hB, hC]
  intro f hf
  simp only [recFacts, List.mem_cons, List.not_mem_nil, or_false] at hf
  rcases hf with rfl | rfl <;>
  · by_cases h1 : a.spec.c1 = 0 <;> by_cases h2 : a.spec.c2 = 0 <;>
      simp [Lin.eval, sumTerms, h1, h2] <;> (try simp [h1, h2] at key) <;> linarith

#print axioms r9_base_sound
#print axioms r9_cong_sound
#print axioms r9_rec_sound

end RulSem.K
