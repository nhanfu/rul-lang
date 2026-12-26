import RulSem.Kernel.R2

/-!
## R10: substitution under a product (D-P76)

`ob::subst_of` reads the equality hyp `X = 0` as a substitution `A := L`: `A` is the first term of `X` with coefficient 1
and `L = A - X` (the other terms negated, the constant negated). `ob::xadd_sig` then gives the image of a form: the name `A`
becomes `L`, and a declared monomial whose pair holds `A` becomes the product of the images of its pair, expanded over the
declared monomials (`ob::xprod`, with `ob::mono_find`). R2 and R12 use this image where they used the renaming `A := B` of
D-M32: the image of a hyp of the obligation may be a hyp of BODY, and (R12) the goal of the obligation is replaced by its
image. With `L = B` this is the old renaming, with `L` a constant it is the value of `A * B` in the case `A = c`, with
`L = B + 1` it is `(B + 1) * (B + 1) = B * B + 2 * B + 1` from `A - B - 1 = 0`.

Extra hypotheses of the theorems: as R2 (`MonoHolds`, and `BODY` holds without a domain, see K-3). The image of an atom the
substitution does not touch (an app atom whose argument holds `A`, a monomial without `A`) is the atom itself, so it keeps
its value under the same valuation: no `NoDep` condition is needed (the valuation does not change, unlike R3 and R11).
-/
namespace RulSem.K

open RulSem.R13

/-- `ob::subst_of`: the first term with coefficient 1, and the other terms in their order. -/
def pick : List (Int × Name) → Option (Name × List (Int × Name))
  | [] => none
  | (c, n) :: r =>
    if c = 1 then some (n, r) else (pick r).map fun p => (p.1, (c, n) :: p.2)

def substOf (x : Lin) : Option (Name × Lin) :=
  (pick x.terms).map fun p => (p.1, { terms := neg p.2, const := -x.const })

theorem pick_sound (ρ : Val) {ts rest : List (Int × Name)} {a : Name} (h : pick ts = some (a, rest)) :
    sumTerms ρ ts = ρ a + sumTerms ρ rest := by
  induction ts generalizing rest with
  | nil => simp [pick] at h
  | cons t r ih =>
    obtain ⟨c, n⟩ := t
    simp only [pick] at h
    by_cases hc : c = 1
    · rw [if_pos hc] at h
      simp only [Option.some.injEq, Prod.mk.injEq] at h
      obtain ⟨rfl, rfl⟩ := h
      subst hc; simp
    · rw [if_neg hc] at h
      simp only [Option.map_eq_some_iff] at h
      obtain ⟨⟨a', rest'⟩, hp, he⟩ := h
      simp only [Prod.mk.injEq] at he
      obtain ⟨rfl, rfl⟩ := he
      rw [sumTerms_cons, sumTerms_cons, ih hp]; ring

theorem substOf_sound {ρ : Val} {x : Lin} {a : Name} {L : Lin} (h : substOf x = some (a, L))
    (hx : x.eval ρ = 0) : ρ a = L.eval ρ := by
  simp only [substOf, Option.map_eq_some_iff] at h
  obtain ⟨⟨a', rest⟩, hp, he⟩ := h
  simp only [Prod.mk.injEq] at he
  obtain ⟨rfl, rfl⟩ := he
  have := pick_sound ρ hp
  simp only [Lin.eval, sumTerms_neg] at hx ⊢
  omega

/-- The product of the term `c * n` and the terms `g`, each pair by `mono_find`. -/
def mulTerm (ms : List Mono) (c : Int) (n : Name) : List (Int × Name) → Option (List (Int × Name))
  | [] => some []
  | (d, m) :: r => do
    let s ← monoFind ms n m
    let tl ← mulTerm ms c n r
    pure ((c * d, s) :: tl)

theorem mulTerm_sound {ρ : Val} {ms : List Mono} (hm : MonoHolds ρ ms) (c : Int) (n : Name)
    (g out : List (Int × Name)) (h : mulTerm ms c n g = some out) :
    sumTerms ρ out = c * ρ n * sumTerms ρ g := by
  induction g generalizing out with
  | nil => simp [mulTerm] at h; subst h; simp
  | cons t r ih =>
    obtain ⟨d, m⟩ := t
    simp only [mulTerm, bind, pure, Option.bind_eq_some_iff, Option.some.injEq] at h
    obtain ⟨s, hs, tl, htl, rfl⟩ := h
    rw [sumTerms_cons, sumTerms_cons, ih tl htl, monoFind_sound hm hs]
    ring

/-- `ob::xprod`: the terms of `f * g` over the declared monomials. -/
def prodTerms (ms : List Mono) (g : Lin) : List (Int × Name) → Option (List (Int × Name))
  | [] => some []
  | (c, n) :: r => do
    let a ← mulTerm ms c n g.terms
    let b ← prodTerms ms g r
    pure (a ++ (c * g.const, n) :: b)

def prodLin (ms : List Mono) (f g : Lin) : Option Lin :=
  (prodTerms ms g f.terms).map fun ts =>
    { terms := ts ++ scale f.const g.terms, const := f.const * g.const }

theorem prodTerms_sound {ρ : Val} {ms : List Mono} (hm : MonoHolds ρ ms) (g : Lin)
    (fs out : List (Int × Name)) (h : prodTerms ms g fs = some out) :
    sumTerms ρ out = sumTerms ρ fs * g.eval ρ := by
  induction fs generalizing out with
  | nil => simp [prodTerms] at h; subst h; simp
  | cons t r ih =>
    obtain ⟨c, n⟩ := t
    simp only [prodTerms, bind, pure, Option.bind_eq_some_iff, Option.some.injEq] at h
    obtain ⟨a, ha, b, hb, rfl⟩ := h
    rw [sumTerms_append, sumTerms_cons, sumTerms_cons, mulTerm_sound hm c n _ a ha, ih b hb]
    simp only [Lin.eval]; ring

theorem prodLin_sound {ρ : Val} {ms : List Mono} (hm : MonoHolds ρ ms) {f g p : Lin}
    (h : prodLin ms f g = some p) : p.eval ρ = f.eval ρ * g.eval ρ := by
  simp only [prodLin, Option.map_eq_some_iff] at h
  obtain ⟨ts, hts, rfl⟩ := h
  have := prodTerms_sound hm g f.terms ts hts
  simp only [Lin.eval, sumTerms_append, scale, sumTerms_map_scale] at this ⊢
  rw [this]; ring

/-- `ob::fx`: the factor `p` after `A := L`, as a form. -/
def fform (a0 : Name) (L : Lin) (p : Name) : Lin :=
  if p = a0 then L else { terms := [(1, p)], const := 0 }

theorem fform_eval {ρ : Val} {a0 : Name} {L : Lin} (hρ : ρ a0 = L.eval ρ) (p : Name) :
    (fform a0 L p).eval ρ = ρ p := by
  unfold fform; split
  · rename_i e; rw [e, hρ]
  · simp [Lin.eval]

/-- One term `c * n` after `A := L` (the body of the loop of `ob::xadd_sig`). -/
def imgTerm (ms : List Mono) (a0 : Name) (L : Lin) (c : Int) (n : Name) : Option Lin :=
  if n = a0 then some { terms := scale c L.terms, const := c * L.const } else
  match monoOf ms n with
  | none => some { terms := [(c, n)], const := 0 }
  | some m =>
    if m.a = a0 ∨ m.b = a0 then
      (prodLin ms (fform a0 L m.a) (fform a0 L m.b)).map fun p =>
        { terms := scale c p.terms, const := c * p.const }
    else some { terms := [(c, n)], const := 0 }

theorem imgTerm_sound {ρ : Val} {ms : List Mono} (hm : MonoHolds ρ ms) {a0 : Name} {L : Lin}
    (hρ : ρ a0 = L.eval ρ) (c : Int) (n : Name) {g : Lin} (h : imgTerm ms a0 L c n = some g) :
    g.eval ρ = c * ρ n := by
  unfold imgTerm at h
  by_cases h1 : n = a0
  · rw [if_pos h1] at h; cases h
    simp only [Lin.eval, scale, sumTerms_map_scale, h1, hρ]; ring
  · rw [if_neg h1] at h
    cases hmo : monoOf ms n with
    | none => rw [hmo] at h; cases h; simp [Lin.eval]
    | some m =>
      rw [hmo] at h
      simp only at h
      have hsym : m.sym = n := by
        have := List.find?_some hmo
        simpa using this
      have hn : ρ n = ρ m.a * ρ m.b := by
        rw [← hsym]; exact hm m (List.mem_of_find?_eq_some hmo)
      by_cases hc : m.a = a0 ∨ m.b = a0
      · rw [if_pos hc] at h
        simp only [Option.map_eq_some_iff] at h
        obtain ⟨p, hp, rfl⟩ := h
        have := prodLin_sound hm hp
        rw [fform_eval hρ, fform_eval hρ] at this
        simp only [Lin.eval, scale, sumTerms_map_scale] at this ⊢
        rw [hn, ← this]; ring
      · rw [if_neg hc] at h; cases h; simp [Lin.eval]

/-- The terms of `ob::xadd_sig`: the images of all terms, appended. -/
def imgTerms (ms : List Mono) (a0 : Name) (L : Lin) : List (Int × Name) → Option Lin
  | [] => some {}
  | (c, n) :: r => do
    let t ← imgTerm ms a0 L c n
    let rest ← imgTerms ms a0 L r
    pure { terms := t.terms ++ rest.terms, const := t.const + rest.const }

/-- `ob::xadd_sig` with `c = 1`: the image of a form. -/
def imgLin (ms : List Mono) (a0 : Name) (L : Lin) (f : Lin) : Option Lin :=
  (imgTerms ms a0 L f.terms).map fun g => { terms := g.terms, const := f.const + g.const }

theorem imgTerms_sound {ρ : Val} {ms : List Mono} (hm : MonoHolds ρ ms) {a0 : Name} {L : Lin}
    (hρ : ρ a0 = L.eval ρ) (ts : List (Int × Name)) {g : Lin} (h : imgTerms ms a0 L ts = some g) :
    g.eval ρ = sumTerms ρ ts := by
  induction ts generalizing g with
  | nil => simp [imgTerms] at h; subst h; simp [Lin.eval]
  | cons t r ih =>
    obtain ⟨c, n⟩ := t
    simp only [imgTerms, bind, pure, Option.bind_eq_some_iff, Option.some.injEq] at h
    obtain ⟨t', ht, rest, hr, rfl⟩ := h
    have e1 := imgTerm_sound hm hρ c n ht
    have e2 := ih hr
    simp only [Lin.eval, sumTerms_append, sumTerms_cons] at e1 e2 ⊢
    omega

theorem imgLin_sound {ρ : Val} {ms : List Mono} (hm : MonoHolds ρ ms) {a0 : Name} {L : Lin}
    (hρ : ρ a0 = L.eval ρ) {f g : Lin} (h : imgLin ms a0 L f = some g) : g.eval ρ = f.eval ρ := by
  simp only [imgLin, Option.map_eq_some_iff] at h
  obtain ⟨g', hg, rfl⟩ := h
  have := imgTerms_sound hm hρ f.terms hg
  simp only [Lin.eval] at this ⊢
  omega

/-- The image of the goal: itself for R2, the image under the substitution of `X` for R12. -/
def goalImg10 (ms : List Mono) (img : Bool) (x g : Lin) : Option Lin :=
  if img then (substOf x).bind fun al => imgLin ms al.1 al.2 g else some g

/-- `ob::r2gen` after D-P76 (R2 with `img = false`, R12 with `img = true`). -/
def R10Check (ms : List Mono) (img : Bool) (o : Ob) (i j : Nat) (K : Int) (body : Ob) : Prop :=
  ∃ x y, o.hyps[i]? = some x ∧ o.hyps[j]? = some y ∧
    isZero { terms := x.terms ++ y.terms, const := x.const + y.const } = true ∧
    (∃ g', goalImg10 ms img x o.goal = some g' ∧
      isZero { terms := g'.terms ++ neg body.goal.terms ++ scale (-K) x.terms,
               const := g'.const - body.goal.const - K * x.const } = true) ∧
    ∀ h' ∈ body.hyps, h' ∈ o.hyps ∨
      ∃ al, substOf x = some al ∧ ∃ h ∈ o.hyps, ∃ h2, imgLin ms al.1 al.2 h = some h2 ∧
        isZero { terms := h'.terms ++ neg h2.terms, const := h'.const - h2.const } = true

theorem r10gen_sound {ms : List Mono} (D : Val → Prop) (hD : ∀ ρ, D ρ → MonoHolds ρ ms)
    (img : Bool) (o body : Ob) (i j : Nat) (K : Int) (hc : R10Check ms img o i j K body)
    (hb : Holds D Top body) : Holds D Top o := by
  obtain ⟨x, y, hx, hy, hz, ⟨g', hg', hgz⟩, hh⟩ := hc
  intro ρ hρ _ hs
  have hm := hD ρ hρ
  have hxm : x ∈ o.hyps := List.mem_of_getElem? hx
  have hym : y ∈ o.hyps := List.mem_of_getElem? hy
  have hx0 : x.eval ρ = 0 := X_zero (hs x hxm) (hs y hym) hz
  have hbody : Sat ρ body.hyps := by
    intro h' hh'
    rcases hh h' hh' with hin | ⟨al, hal, h, hhm, h2, hs2, hz2⟩
    · exact hs h' hin
    · have e := eval_eq_of_isZero (ρ := ρ) hz2
      have e2 := imgLin_sound hm (substOf_sound hal hx0) hs2
      rw [e, e2]; exact hs h hhm
  have hgb := hb ρ hρ trivial hbody
  have hge : g'.eval ρ = o.goal.eval ρ := by
    unfold goalImg10 at hg'
    split at hg'
    · simp only [Option.bind_eq_some_iff] at hg'
      obtain ⟨al, hal, hs2⟩ := hg'
      exact imgLin_sound hm (substOf_sound hal hx0) hs2
    · cases hg'; rfl
  have := isZero_sound ρ _ hgz
  simp only [Lin.eval, sumTerms_append, sumTerms_neg, scale, sumTerms_map_scale] at this hx0
  have hx0' : x.const + sumTerms ρ x.terms = 0 := hx0
  have hgb' : 0 ≤ body.goal.const + sumTerms ρ body.goal.terms := hgb
  have hge' : g'.const + sumTerms ρ g'.terms = o.goal.const + sumTerms ρ o.goal.terms := hge
  show 0 ≤ o.goal.const + sumTerms ρ o.goal.terms
  have : (-K) * (x.const + sumTerms ρ x.terms) = (-K) * 0 := by rw [hx0']
  nlinarith

/-- R12 with the substitution `A := L`: `rule R12 I J K BODY`. -/
theorem r10_sound {ms : List Mono} (D : Val → Prop) (hD : ∀ ρ, D ρ → MonoHolds ρ ms)
    (o body : Ob) (i j : Nat) (K : Int) (hc : R10Check ms true o i j K body)
    (hb : Holds D Top body) : Holds D Top o := r10gen_sound D hD true o body i j K hc hb

/-- R2 with the images of the hyps under `A := L`: `rule R2 I J K BODY`. -/
theorem r10_r2_sound {ms : List Mono} (D : Val → Prop) (hD : ∀ ρ, D ρ → MonoHolds ρ ms)
    (o body : Ob) (i j : Nat) (K : Int) (hc : R10Check ms false o i j K body)
    (hb : Holds D Top body) : Holds D Top o := r10gen_sound D hD false o body i j K hc hb

/-- The case of the fixture `accept/r10_const`: `A := 3` turns the monomial `i * i` into `9`. -/
example : substOf { terms := [(1, 0)], const := -3 } = some (0, { terms := [], const := 3 }) := rfl

#print axioms r10_sound
#print axioms r10_r2_sound

end RulSem.K
