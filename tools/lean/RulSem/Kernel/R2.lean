import RulSem.Kernel.R1

/-!
## R2 and R12: equality substitution (D-M19, D-M32, D-P18)

`rule R2 I J K BODY`: hyps `I` and `J` are `X >= 0` and `-X >= 0`, so `X = 0`. `BODY` is an earlier
accepted obligation whose hyps are hyps of this obligation or images of them under `A := B` (where
`X = A - B`), and `goal - goal(BODY) - K * X` is identically zero. R12 is the same rule with the goal
renamed under `A := B` first. The image of a name renames `A` to `B`, and a declared monomial whose
pair holds `A` to the declared monomial of the renamed pair (`ob::sig`).

The theorem needs two things the kernel does not check, found while writing it:
* `BODY` holds without a domain (`Holds D Top body`). The kernel only tests that `BODY` was accepted,
  and an accepted R3 or R4 obligation holds for `VAR >= 0` only. `counterexamples/r2_universal_body.oblig`
  is accepted by the kernel and claims `x = 0 => v >= 0`.
* `D` gives the `mono` lines (`MonoHolds`).
-/
namespace RulSem.K

open RulSem.R13

def monoOf (ms : List Mono) (n : Name) : Option Mono := ms.find? (·.sym == n)

def ren (a0 b0 n : Name) : Name := if n = a0 then b0 else n

theorem ren_val {ρ : Val} {a0 b0 : Name} (hab : ρ a0 = ρ b0) (n : Name) : ρ (ren a0 b0 n) = ρ n := by
  unfold ren; split
  · rename_i e; rw [e]; exact hab.symm
  · rfl

/-- `ob::sig`. -/
def sigName (ms : List Mono) (a0 b0 n : Name) : Option Name :=
  if n = a0 then some b0 else
  match monoOf ms n with
  | none => some n
  | some m =>
    if ren a0 b0 m.a = m.a ∧ ren a0 b0 m.b = m.b then some n
    else monoFind ms (ren a0 b0 m.a) (ren a0 b0 m.b)

theorem sigName_sound {ρ : Val} {ms : List Mono} (hm : MonoHolds ρ ms) {a0 b0 n n' : Name}
    (hab : ρ a0 = ρ b0) (h : sigName ms a0 b0 n = some n') : ρ n' = ρ n := by
  unfold sigName at h
  by_cases h1 : n = a0
  · rw [if_pos h1] at h; cases h; rw [h1]; exact hab.symm
  · rw [if_neg h1] at h
    cases hmo : monoOf ms n with
    | none => rw [hmo] at h; simp at h; rw [h]
    | some m =>
      rw [hmo] at h
      simp only at h
      have hsym : m.sym = n := by
        have := List.find?_some hmo
        simpa using this
      have hmem : m ∈ ms := List.mem_of_find?_eq_some hmo
      have hn : ρ n = ρ m.a * ρ m.b := by rw [← hsym]; exact hm m hmem
      by_cases hc : ren a0 b0 m.a = m.a ∧ ren a0 b0 m.b = m.b
      · rw [if_pos hc] at h; simp at h; rw [h]
      · rw [if_neg hc] at h
        rw [monoFind_sound hm h, hn, ren_val hab, ren_val hab]

def sigTerms (ms : List Mono) (a0 b0 : Name) : List (Int × Name) → Option (List (Int × Name))
  | [] => some []
  | (c, n) :: r => do
    let n' ← sigName ms a0 b0 n
    let r' ← sigTerms ms a0 b0 r
    pure ((c, n') :: r')

def sigLin (ms : List Mono) (a0 b0 : Name) (f : Lin) : Option Lin :=
  (sigTerms ms a0 b0 f.terms).map fun ts => { terms := ts, const := f.const }

theorem sigTerms_sound {ρ : Val} {ms : List Mono} (hm : MonoHolds ρ ms) {a0 b0 : Name}
    (hab : ρ a0 = ρ b0) (ts ts' : List (Int × Name)) (h : sigTerms ms a0 b0 ts = some ts') :
    sumTerms ρ ts' = sumTerms ρ ts := by
  induction ts generalizing ts' with
  | nil => simp [sigTerms] at h; subst h; rfl
  | cons t ts ih =>
    obtain ⟨c, n⟩ := t
    simp only [sigTerms, bind, pure, Option.bind_eq_some_iff, Option.some.injEq] at h
    obtain ⟨n', hn, r', hr, rfl⟩ := h
    rw [sumTerms_cons, sumTerms_cons, ih r' hr, sigName_sound hm hab hn]

theorem sigLin_sound {ρ : Val} {ms : List Mono} (hm : MonoHolds ρ ms) {a0 b0 : Name}
    (hab : ρ a0 = ρ b0) {f g : Lin} (h : sigLin ms a0 b0 f = some g) : g.eval ρ = f.eval ρ := by
  simp only [sigLin, Option.map_eq_some_iff] at h
  obtain ⟨ts, hts, rfl⟩ := h
  simp [Lin.eval, sigTerms_sound hm hab _ _ hts]

/-- `ob::subpair`: `X = A - B` (or `B - A` with the signs the other way), no constant. -/
def subpair (x : Lin) : Option (Name × Name) :=
  match x.terms with
  | [(c0, n0), (c1, n1)] =>
    if x.const ≠ 0 then none
    else if c0 = 1 ∧ c1 = -1 then some (n0, n1)
    else if c0 = -1 ∧ c1 = 1 then some (n1, n0)
    else none
  | _ => none

theorem subpair_sound {ρ : Val} {x : Lin} {a b : Name} (h : subpair x = some (a, b))
    (hx : x.eval ρ = 0) : ρ a = ρ b := by
  unfold subpair at h
  cases ht : x.terms with
  | nil => simp [ht] at h
  | cons t1 r1 =>
    cases r1 with
    | nil => simp [ht] at h
    | cons t2 r2 =>
      cases r2 with
      | cons t3 r3 => simp [ht] at h
      | nil =>
        obtain ⟨c0, n0⟩ := t1
        obtain ⟨c1, n1⟩ := t2
        simp only [ht] at h
        simp only [Lin.eval, ht, sumTerms_cons, sumTerms_nil] at hx
        by_cases hk : x.const ≠ 0
        · rw [if_pos hk] at h; simp at h
        · rw [if_neg hk] at h
          have hk0 : x.const = 0 := by omega
          by_cases h1 : c0 = 1 ∧ c1 = -1
          · rw [if_pos h1] at h; simp at h; obtain ⟨rfl, rfl⟩ := h
            obtain ⟨e1, e2⟩ := h1; subst e1; subst e2; omega
          · rw [if_neg h1] at h
            by_cases h2 : c0 = -1 ∧ c1 = 1
            · rw [if_pos h2] at h; simp at h; obtain ⟨rfl, rfl⟩ := h
              obtain ⟨e1, e2⟩ := h2; subst e1; subst e2; omega
            · rw [if_neg h2] at h; simp at h

/-- `isZero` of `a - b`: the two forms have the same value. -/
theorem eval_eq_of_isZero {ρ : Val} {a b : Lin}
    (h : isZero { terms := a.terms ++ neg b.terms, const := a.const - b.const } = true) :
    a.eval ρ = b.eval ρ := by
  have := isZero_sound ρ _ h
  simp only [Lin.eval, sumTerms_append, sumTerms_neg] at this ⊢
  omega

theorem X_zero {ρ : Val} {x y : Lin} (hx : 0 ≤ x.eval ρ) (hy : 0 ≤ y.eval ρ)
    (h : isZero { terms := x.terms ++ y.terms, const := x.const + y.const } = true) :
    x.eval ρ = 0 := by
  have := isZero_sound ρ _ h
  simp only [Lin.eval, sumTerms_append] at this hx hy ⊢
  omega

/-- The image of the goal: itself for R2, the renamed form for R12 (`img`). -/
def goalImg (ms : List Mono) (img : Bool) (x g : Lin) : Option Lin :=
  if img then (subpair x).bind fun ab => sigLin ms ab.1 ab.2 g else some g

/-- `ob::r2gen` (R2 with `img = false`, R12 with `img = true`). -/
def R2Check (ms : List Mono) (img : Bool) (o : Ob) (i j : Nat) (K : Int) (body : Ob) : Prop :=
  ∃ x y, o.hyps[i]? = some x ∧ o.hyps[j]? = some y ∧
    isZero { terms := x.terms ++ y.terms, const := x.const + y.const } = true ∧
    (∃ g', goalImg ms img x o.goal = some g' ∧
      isZero { terms := g'.terms ++ neg body.goal.terms ++ scale (-K) x.terms,
               const := g'.const - body.goal.const - K * x.const } = true) ∧
    ∀ h' ∈ body.hyps, h' ∈ o.hyps ∨
      ∃ ab, subpair x = some ab ∧ ∃ h ∈ o.hyps, ∃ h2, sigLin ms ab.1 ab.2 h = some h2 ∧
        isZero { terms := h'.terms ++ neg h2.terms, const := h'.const - h2.const } = true

theorem r2gen_sound {ms : List Mono} (D : Val → Prop) (hD : ∀ ρ, D ρ → MonoHolds ρ ms)
    (img : Bool) (o body : Ob) (i j : Nat) (K : Int) (hc : R2Check ms img o i j K body)
    (hb : Holds D Top body) : Holds D Top o := by
  obtain ⟨x, y, hx, hy, hz, ⟨g', hg', hgz⟩, hh⟩ := hc
  intro ρ hρ _ hs
  have hm := hD ρ hρ
  have hxm : x ∈ o.hyps := List.mem_of_getElem? hx
  have hym : y ∈ o.hyps := List.mem_of_getElem? hy
  have hx0 : x.eval ρ = 0 := X_zero (hs x hxm) (hs y hym) hz
  have hbody : Sat ρ body.hyps := by
    intro h' hh'
    rcases hh h' hh' with hin | ⟨ab, hab, h, hhm, h2, hs2, hz2⟩
    · exact hs h' hin
    · have e := eval_eq_of_isZero (ρ := ρ) hz2
      have e2 := sigLin_sound hm (subpair_sound hab hx0) hs2
      rw [e, e2]; exact hs h hhm
  have hgb := hb ρ hρ trivial hbody
  have hge : g'.eval ρ = o.goal.eval ρ := by
    unfold goalImg at hg'
    split at hg'
    · simp only [Option.bind_eq_some_iff] at hg'
      obtain ⟨ab, hab, hs2⟩ := hg'
      exact sigLin_sound hm (subpair_sound hab hx0) hs2
    · cases hg'; rfl
  have := isZero_sound ρ _ hgz
  simp only [Lin.eval, sumTerms_append, sumTerms_neg, scale, sumTerms_map_scale] at this hx0
  have hx0' : x.const + sumTerms ρ x.terms = 0 := hx0
  have hgb' : 0 ≤ body.goal.const + sumTerms ρ body.goal.terms := hgb
  have hge' : g'.const + sumTerms ρ g'.terms = o.goal.const + sumTerms ρ o.goal.terms := hge
  show 0 ≤ o.goal.const + sumTerms ρ o.goal.terms
  have : (-K) * (x.const + sumTerms ρ x.terms) = (-K) * 0 := by rw [hx0']
  nlinarith

theorem r2_sound {ms : List Mono} (D : Val → Prop) (hD : ∀ ρ, D ρ → MonoHolds ρ ms)
    (o body : Ob) (i j : Nat) (K : Int) (hc : R2Check ms false o i j K body)
    (hb : Holds D Top body) : Holds D Top o := r2gen_sound D hD false o body i j K hc hb

theorem r12_sound {ms : List Mono} (D : Val → Prop) (hD : ∀ ρ, D ρ → MonoHolds ρ ms)
    (o body : Ob) (i j : Nat) (K : Int) (hc : R2Check ms true o i j K body)
    (hb : Holds D Top body) : Holds D Top o := r2gen_sound D hD true o body i j K hc hb

#print axioms r2_sound
#print axioms r12_sound

end RulSem.K
