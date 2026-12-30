import RulSem.CrossCheckerPoly

namespace RulSem.CrossChecker.Proof

structure Related (s : Table) (parameters : List (Name × Poly)) (u e : World) (ν μ : Nat → Int) : Prop where
  here : Models s u ν
  there : Models s e μ
  fn : e.fn = u.fn
  log : e.log = u.log
  images : ∀ t ∈ parameters, worth ν t.2 = e.val t.1

theorem Related.before {s t : Table} (h : Extends s t) {parameters : List (Name × Poly)} {u e : World}
    {ν μ : Nat → Int} (r : Related t parameters u e ν μ) : Related s parameters u e ν μ :=
  ⟨r.here.before h, r.there.before h, r.fn, r.log, r.images⟩

structure Fine (F : File) (parameters : List (Name × Poly)) (s : Placing) : Prop where
  good : Good F s.table
  images : ∀ i p, s.images[i]? = some p → ∀ u e ν μ, Related s.table parameters u e ν μ → worth ν p = μ i

structure Places (F : File) (parameters : List (Name × Poly)) (s t : Placing) (p : Poly)
    (v : (Nat → Int) → Int) : Prop where
  extends_ : Extends s.table t.table
  fine : Fine F parameters t
  worth : ∀ u e ν μ, Related t.table parameters u e ν μ → Proof.worth ν p = v μ

def Finds (F : File) (parameters : List (Name × Poly)) (look : Placing → Nat → Option (Placing × Poly)) : Prop :=
  ∀ s i t p, Fine F parameters s → look s i = some (t, p) → Places F parameters s t p fun μ => μ i

variable {F : File} {parameters : List (Name × Poly)} {look : Placing → Nat → Option (Placing × Poly)}

theorem factors_places (hl : Finds F parameters look) (x : List Nat) (s t : Placing) (p q : Poly)
    (hs : Fine F parameters s) (h : productImage look s p x = some (t, q)) :
    Extends s.table t.table ∧ Fine F parameters t ∧
      ∀ u e ν μ, Related t.table parameters u e ν μ → worth ν q = worth ν p * factors μ x := by
  induction x generalizing s p with
  | nil =>
    simp only [productImage, Option.some.injEq, Prod.mk.injEq] at h
    obtain ⟨rfl, rfl⟩ := h
    exact ⟨Extends.refl _, hs, fun _ _ _ _ _ => by simp⟩
  | cons a rest ih =>
    simp only [productImage, Option.bind_eq_bind, Option.bind_eq_some_iff] at h
    obtain ⟨⟨s1, p1⟩, h1, r, h2, h3⟩ := h
    have m := hl _ _ _ _ hs h1
    obtain ⟨e1, f1, v1⟩ := ih _ _ m.fine h3
    refine ⟨m.extends_.trans e1, f1, fun u e ν μ hr => ?_⟩
    rw [v1 u e ν μ hr, times_worth ν h2, m.worth u e ν μ (hr.before e1), factors_cons]; ring

theorem sum_places (hl : Finds F parameters look) (q : Poly) (s t : Placing) (p : Poly)
    (hs : Fine F parameters s) (h : sumImage look s q = some (t, p)) :
    Places F parameters s t p fun μ => worth μ q := by
  induction q generalizing s t p with
  | nil =>
    simp only [sumImage, Option.some.injEq, Prod.mk.injEq] at h
    obtain ⟨rfl, rfl⟩ := h
    exact ⟨Extends.refl _, hs, fun _ _ _ _ _ => rfl⟩
  | cons c rest ih =>
    obtain ⟨x, c⟩ := c
    simp only [sumImage, Option.bind_eq_bind, Option.bind_eq_some_iff, Option.some.injEq, Prod.mk.injEq] at h
    obtain ⟨⟨s1, p1⟩, h1, ⟨s2, p2⟩, h2, rfl, rfl⟩ := h
    obtain ⟨e1, f1, v1⟩ := factors_places hl _ _ _ _ _ hs h1
    have m2 := ih _ _ _ f1 h2
    refine ⟨e1.trans m2.extends_, m2.fine, fun u e ν μ hr => ?_⟩
    rw [worth_merge, worth_scale, v1 u e ν μ (hr.before m2.extends_), m2.worth u e ν μ hr, worth_cons]
    simp

theorem poly_places (hl : Finds F parameters look) {q : Poly} {s t : Placing} {p : Poly}
    (hs : Fine F parameters s) (h : polyImage look s q = some (t, p)) :
    Places F parameters s t p fun μ => worth μ q := by
  simp only [polyImage, Option.bind_eq_bind, Option.bind_eq_some_iff, Option.some.injEq, Prod.mk.injEq] at h
  obtain ⟨⟨s1, p1⟩, h1, r, h2, rfl, rfl⟩ := h
  have m := sum_places hl _ _ _ _ hs h1
  exact ⟨m.extends_, m.fine, fun u e ν μ hr => by rw [← capped_some h2]; exact m.worth u e ν μ hr⟩

theorem kept {s : Placing} {t : Table} (hs : Fine F parameters s) (he : Extends s.table t) (ht : Good F t) :
    Fine F parameters { s with table := t } :=
  ⟨ht, fun i p hp u e ν μ hr => hs.images i p hp u e ν μ (hr.before he)⟩

theorem new_places (hl : Finds F parameters look) {s t : Placing} {a : Atom} {p : Poly}
    (hs : Fine F parameters s) (h : newImage parameters look s a = some (t, p)) :
    Extends s.table t.table ∧ Fine F parameters t ∧
      ∀ u e ν μ, Related t.table parameters u e ν μ → worth ν p = Atom.value e μ a := by
  unfold newImage at h
  split at h
  · rename_i x
    simp only [Option.map_eq_some_iff, Prod.mk.injEq] at h
    obtain ⟨c, hc, rfl, rfl⟩ := h
    have hx := List.find?_some hc
    simp only [decide_eq_true_eq] at hx
    refine ⟨Extends.refl _, hs, fun u e ν μ hr => ?_⟩
    rw [hr.images c (List.mem_of_find?_eq_some hc), hx]; rfl
  · rename_i f q
    simp only [Option.bind_eq_bind, Option.bind_eq_some_iff, Option.map_eq_some_iff, Placing.keep, Prod.mk.injEq] at h
    obtain ⟨⟨s1, p1⟩, h1, ⟨t1, r1⟩, h2, rfl, rfl⟩ := h
    have m := poly_places hl hs h1
    obtain ⟨e1, g1, v1⟩ := atom_makes m.fine.good h2
    refine ⟨m.extends_.trans e1, kept m.fine e1 g1, fun u e ν μ hr => ?_⟩
    rw [v1 u ν hr.here]
    simp only [Atom.value, hr.fn, m.worth u e ν μ (hr.before e1)]
  · rename_i q
    simp only [Option.bind_eq_bind, Option.bind_eq_some_iff, Option.map_eq_some_iff, Placing.keep, Prod.mk.injEq] at h
    obtain ⟨⟨s1, p1⟩, h1, ⟨t1, r1⟩, h2, rfl, rfl⟩ := h
    have m := poly_places hl hs h1
    obtain ⟨e1, g1, v1⟩ := atom_makes m.fine.good h2
    refine ⟨m.extends_.trans e1, kept m.fine e1 g1, fun u e ν μ hr => ?_⟩
    rw [v1 u ν hr.here]
    simp only [Atom.value, hr.log, m.worth u e ν μ (hr.before e1)]
  · rename_i q r
    simp only [Option.bind_eq_bind, Option.bind_eq_some_iff, Option.map_eq_some_iff, Placing.keep, Prod.mk.injEq] at h
    obtain ⟨⟨s1, p1⟩, h1, ⟨s2, p2⟩, h2, ⟨t1, r1⟩, h3, rfl, rfl⟩ := h
    have m1 := poly_places hl hs h1
    have m2 := poly_places hl m1.fine h2
    obtain ⟨e1, g1, g2, v1⟩ := least_step m2.fine.good.sorted h3
    refine ⟨(m1.extends_.trans m2.extends_).trans e1, kept m2.fine e1 (good_extends m2.fine.good e1 g1 g2),
      fun u e ν μ hr => ?_⟩
    rw [v1 u ν hr.here]
    simp only [Atom.value, m1.worth u e ν μ (hr.before (m2.extends_.trans e1)), m2.worth u e ν μ (hr.before e1)]

theorem atom_places (F : File) (parameters : List (Name × Poly)) (fuel : Nat) :
    Finds F parameters (atomImage parameters fuel) := by
  induction fuel with
  | zero => intro s i t p _ h; simp [atomImage] at h
  | succ fuel ih =>
    intro s i t p hs h
    unfold atomImage at h
    split at h
    · rename_i q hq
      simp only [Option.some.injEq, Prod.mk.injEq] at h
      obtain ⟨rfl, rfl⟩ := h
      exact ⟨Extends.refl _, hs, hs.images i q hq⟩
    · simp only [Option.bind_eq_bind, Option.bind_eq_some_iff, Option.some.injEq, Prod.mk.injEq] at h
      obtain ⟨known, hk, ⟨s1, p1⟩, h1, rfl, rfl⟩ := h
      obtain ⟨e1, f1, v1⟩ := new_places ih hs h1
      have value : ∀ u e ν μ, Related s1.table parameters u e ν μ → worth ν p1 = μ i := by
        intro u e ν μ hr
        rw [v1 u e ν μ hr, hr.there i known (e1 i known hk)]
      refine ⟨e1, ⟨f1.good, ?_⟩, value⟩
      intro j q hj u e ν μ hr
      simp only [Std.HashMap.getElem?_insert] at hj
      split at hj
      · rename_i hij
        simp only [beq_iff_eq] at hij
        simp only [Option.some.injEq] at hj
        subst hij hj
        exact value u e ν μ hr
      · exact f1.images j q hj u e ν μ hr

theorem placed_sound {s t : Table} {clause p : Poly} (hs : Good F s) (h : placed s parameters clause = some (t, p)) :
    Extends s t ∧ Good F t ∧ ∀ u e ν μ, Related t parameters u e ν μ → worth ν p = worth μ clause := by
  simp only [placed, Option.map_eq_some_iff, Prod.mk.injEq] at h
  obtain ⟨⟨s1, p1⟩, h1, rfl, rfl⟩ := h
  have m := poly_places (atom_places F parameters _) ⟨hs, by simp⟩ h1
  exact ⟨m.extends_, m.fine.good, m.worth⟩

end RulSem.CrossChecker.Proof
