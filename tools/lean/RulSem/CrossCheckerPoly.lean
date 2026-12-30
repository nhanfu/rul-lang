import RulSem.CrossCheckerLaw
import RulSem.CrossCheckerRun
import Mathlib.Algebra.BigOperators.Group.List.Basic

namespace RulSem.CrossChecker.Proof

def factors (ν : Nat → Int) (x : List Nat) : Int := (x.map ν).prod

def worth (ν : Nat → Int) (p : Poly) : Int := (p.map fun t => t.2 * factors ν t.1).sum

variable (ν : Nat → Int)

@[simp] theorem worth_nil : worth ν [] = 0 := rfl

@[simp] theorem worth_cons (t : List Nat × Int) (p : Poly) : worth ν (t :: p) = t.2 * factors ν t.1 + worth ν p := by
  simp [worth]

@[simp] theorem factors_nil : factors ν [] = 1 := rfl

@[simp] theorem factors_cons (a : Nat) (x : List Nat) : factors ν (a :: x) = ν a * factors ν x := by simp [factors]

@[simp] theorem worth_constant (c : Int) : worth ν (constant c) = c := by
  unfold constant; split <;> simp_all

@[simp] theorem worth_merge (p q : Poly) : worth ν (polyMerge p q) = worth ν p + worth ν q := by
  induction p, q using polyMerge.induct with
  | case1 q => simp [polyMerge]
  | case2 p h => cases p <;> simp [polyMerge]
  | case3 a p x b q h ih =>
    rw [polyMerge, ite_eq_left rfl, ite_eq_left h, ih]
    have : a * factors ν x + b * factors ν x = 0 := by rw [← add_mul, h, zero_mul]
    simp only [worth_cons]; linarith
  | case4 a p x b q h ih =>
    rw [polyMerge, ite_eq_left rfl, ite_eq_right h]
    simp only [worth_cons, ih]; ring
  | case5 x a p y b q h1 h2 ih =>
    rw [polyMerge, ite_eq_right h1, ite_eq_left h2]
    simp only [worth_cons, ih]; ring
  | case6 x a p y b q h1 h2 ih =>
    rw [polyMerge, ite_eq_right h1, ite_eq_right h2]
    simp only [worth_cons, ih]; ring

@[simp] theorem worth_scale (c : Int) (p : Poly) : worth ν (polyScale c p) = c * worth ν p := by
  unfold polyScale
  split
  · simp_all
  · induction p with
    | nil => simp
    | cons t p ih => simp only [List.map_cons, worth_cons, ih]; ring

theorem factors_joined (x y : List Nat) : factors ν (joined x y) = factors ν x * factors ν y := by
  have : (joined x y).Perm (x ++ y) := List.merge_perm_append _
  rw [factors, (this.map ν).prod_eq]
  simp [factors]

theorem worth_term (x : List Nat) (c : Int) (q : Poly) :
    worth ν (termTimes x c q) = c * factors ν x * worth ν q := by
  induction q with
  | nil => simp [termTimes]
  | cons t q ih =>
    obtain ⟨y, d⟩ := t
    simp only [termTimes, worth_merge, worth_cons, worth_nil, factors_joined, ih]; ring

theorem worth_all (p q : Poly) : worth ν (allTimes p q) = worth ν p * worth ν q := by
  induction p with
  | nil => simp [allTimes]
  | cons t p ih =>
    obtain ⟨x, c⟩ := t
    simp only [allTimes, worth_merge, worth_cons, worth_term, ih]; ring

theorem capped_some {p q : Poly} (h : capped p = some q) : p = q := by
  unfold capped at h; split at h <;> simp_all

theorem plus_worth {p q r : Poly} {c : Int} (h : polyPlus p q c = some r) : worth ν r = worth ν p + c * worth ν q := by
  rw [← capped_some h]; simp

theorem times_worth {p q r : Poly} (h : polyTimes p q = some r) : worth ν r = worth ν p * worth ν q := by
  rw [← capped_some h, worth_all]

def Atom.value (w : World) (ν : Nat → Int) : Atom → Int
  | .name x => w.val x
  | .app f p => w.fn f (worth ν p)
  | .ilog2 p => w.log (worth ν p)
  | .min p q => RulSem.Math.min (worth ν p) (worth ν q)

def Models (s : Table) (w : World) (ν : Nat → Int) : Prop :=
  ∀ (i : Nat) (a : Known), s.atoms[i]? = some a → ν i = Atom.value w ν a.atom

def Extends (s t : Table) : Prop := ∀ (i : Nat) (a : Known), s.atoms[i]? = some a → t.atoms[i]? = some a

theorem Extends.refl (s : Table) : Extends s s := fun _ _ h => h

theorem Extends.trans {s t u : Table} (h : Extends s t) (g : Extends t u) : Extends s u :=
  fun i a ha => g i a (h i a ha)

theorem Models.before {s t : Table} (h : Extends s t) {w : World} {ν : Nat → Int} (m : Models t w ν) : Models s w ν :=
  fun i a ha => m i a (h i a ha)

structure Sorted (s : Table) : Prop where
  small : ∀ (i : Nat) (a : Known), s.atoms[i]? = some a → ∀ j ∈ a.atom.refs, j < i
  names : ∀ (i : Nat) (a : Known), s.atoms[i]? = some a → ∀ j ∈ a.atom.refs, ∀ x ∈ s.namesOf j, x ∈ a.names
  own : ∀ (i : Nat) (a : Known) (x : Name), s.atoms[i]? = some a → a.atom = .name x → x ∈ a.names

structure Good (F : File) (s : Table) : Prop where
  sorted : Sorted s
  meanings : ∀ x p, s.meanings[x]? = some p → ∀ w ν, Fits F w → Models s w ν → worth ν p = w.val x

theorem worth_congr {ν μ : Nat → Int} {p : Poly} (h : ∀ i ∈ Poly.atoms p, ν i = μ i) : worth ν p = worth μ p := by
  induction p with
  | nil => rfl
  | cons t p ih =>
    simp only [Poly.atoms, List.flatMap_cons, List.mem_append] at h
    have : factors ν t.1 = factors μ t.1 := by
      unfold factors
      rw [List.map_congr_left fun i hi => h i (.inl hi)]
    rw [worth_cons, worth_cons, this, ih fun i hi => h i (.inr hi)]

theorem atom_congr {w u : World} (hf : u.fn = w.fn) (hl : u.log = w.log) {ν μ : Nat → Int} {a : Atom}
    (h : ∀ i ∈ a.refs, μ i = ν i) (hx : ∀ x, a = .name x → u.val x = w.val x) :
    Atom.value u μ a = Atom.value w ν a := by
  cases a with
  | name x => exact hx x rfl
  | app f p => simp only [Atom.value, hf, worth_congr h]
  | ilog2 p => simp only [Atom.value, hl, worth_congr h]
  | min p q =>
    simp only [Atom.refs, List.mem_append] at h
    simp only [Atom.value, worth_congr fun i hi => h i (.inl hi), worth_congr fun i hi => h i (.inr hi)]

def guess (s : Table) (w : World) : Nat → Nat → Int
  | 0, _ => 0
  | n + 1, i => match s.atoms[i]? with
    | some a => Atom.value w (guess s w n) a.atom
    | none => 0

theorem guess_stable {s : Table} (h : Sorted s) (w : World) (n i : Nat) (hi : i < n) :
    guess s w n i = guess s w (n + 1) i := by
  induction n generalizing i with
  | zero => omega
  | succ n ih =>
    rw [guess, guess]
    split
    · rename_i a ha
      refine atom_congr rfl rfl (fun j hj => ih j ?_) (fun _ _ => rfl)
      have := h.small i a ha j hj; omega
    · rfl

theorem model_exists {s : Table} (h : Sorted s) (w : World) : ∃ ν, Models s w ν := by
  refine ⟨guess s w (s.atoms.size + 1), fun i a ha => ?_⟩
  have hi : i < s.atoms.size := by
    by_contra hc
    rw [Array.getElem?_eq_none (by omega)] at ha
    simp at ha
  rw [guess_stable h w _ i (by omega), guess, ha]

theorem models_same {s : Table} (h : Sorted s) {w u : World} (hf : u.fn = w.fn) (hl : u.log = w.log)
    {ν μ : Nat → Int} (hν : Models s w ν) (hμ : Models s u μ) (names : List Name)
    (hx : ∀ x ∈ names, u.val x = w.val x) (i : Nat) (hi : i < s.atoms.size) (hn : ∀ x ∈ s.namesOf i, x ∈ names) :
    μ i = ν i := by
  induction i using Nat.strong_induction_on with
  | _ i ih =>
    have ha : s.atoms[i]? = some s.atoms[i] := Array.getElem?_eq_getElem hi
    have hnames : s.namesOf i = s.atoms[i].names := by simp [Table.namesOf, ha]
    rw [hν i _ ha, hμ i _ ha]
    rw [hnames] at hn
    refine atom_congr hf hl (fun j hj => ?_) (fun x hax => hx x (hn x (h.own i _ x ha hax)))
    have hj' := h.small i _ ha j hj
    exact ih j hj' (by omega) fun x hxj => hn x (h.names i _ ha j hj x hxj)

structure Makes (F : File) (s t : Table) (p : Poly) (v : World → Int) : Prop where
  extends_ : Extends s t
  good : Good F t
  worth : ∀ w ν, Fits F w → Models t w ν → Proof.worth ν p = v w

theorem namesOf_extends {s t : Table} (h : Extends s t) {i : Nat} (hi : i < s.atoms.size) : t.namesOf i = s.namesOf i := by
  have ha : s.atoms[i]? = some s.atoms[i] := Array.getElem?_eq_getElem hi
  simp only [Table.namesOf, ha, h i _ ha]

theorem push_extends (s : Table) (k : Known) (index : Std.HashMap Atom Nat) :
    Extends s { s with atoms := s.atoms.push k, index := index } := by
  intro i a ha
  have hi : i < s.atoms.size := by
    by_contra hc
    rw [Array.getElem?_eq_none (by omega)] at ha
    simp at ha
  simp only [Array.getElem?_push, ite_eq_right (by omega : ¬ i = s.atoms.size), ha]

theorem intern_step {s t : Table} {a : Atom} {p : Poly} (hs : Sorted s) (h : intern s a = some (t, p)) :
    Extends s t ∧ Sorted t ∧ t.meanings = s.meanings ∧ ∀ w ν, Models t w ν → worth ν p = Atom.value w ν a := by
  unfold intern at h
  split at h
  · rename_i i hi
    split at h
    · rename_i hc
      simp only [Option.some.injEq, Prod.mk.injEq] at h
      obtain ⟨rfl, rfl⟩ := h
      refine ⟨Extends.refl _, hs, rfl, fun w ν hm => ?_⟩
      simp only [Option.map_eq_some_iff] at hc
      obtain ⟨k, hk, rfl⟩ := hc
      simp [hm i k hk]
    · simp at h
  · split at h
    swap
    · simp at h
    rename_i hsmall
    dsimp only at h
    split at h
    swap
    · simp at h
    rename_i hnames
    simp only [Option.some.injEq, Prod.mk.injEq] at h
    obtain ⟨rfl, rfl⟩ := h
    simp only [List.all_eq_true, decide_eq_true_eq, List.contains_iff_mem] at hsmall hnames
    have hext := push_extends s ⟨a, s.namesFor a⟩ (s.index.insert a s.atoms.size)
    refine ⟨hext, ⟨?_, ?_, ?_⟩, rfl, fun w ν hm => ?_⟩
    · intro i b hb j hj
      simp only [Array.getElem?_push] at hb
      split at hb
      · simp only [Option.some.injEq] at hb
        subst hb; rename_i hi; rw [hi]; exact hsmall j hj
      · exact hs.small i b hb j hj
    · intro i b hb j hj x hx
      simp only [Array.getElem?_push] at hb
      split at hb
      · simp only [Option.some.injEq] at hb
        subst hb
        rw [namesOf_extends hext (hsmall j hj)] at hx
        exact hnames j hj x hx
      · have hi : i < s.atoms.size := by
          by_contra hc
          rw [Array.getElem?_eq_none (by omega)] at hb
          simp at hb
        have := hs.small i b hb j hj
        rw [namesOf_extends hext (by omega)] at hx
        exact hs.names i b hb j hj x hx
    · intro i b x hb hbx
      simp only [Array.getElem?_push] at hb
      split at hb
      · simp only [Option.some.injEq] at hb
        subst hb
        dsimp only at hbx
        subst hbx; simp [Table.namesFor]
      · exact hs.own i b x hb hbx
    · have := hm s.atoms.size ⟨a, _⟩ (by simp only [Array.getElem?_push, ite_eq_left]; rfl)
      simp [this]

theorem good_extends {F : File} {s t : Table} (hs : Good F s) (he : Extends s t) (ht : Sorted t)
    (hm : t.meanings = s.meanings) : Good F t :=
  ⟨ht, fun x p hp w ν hw hν => hs.meanings x p (hm ▸ hp) w ν hw (hν.before he)⟩

theorem math_min_comm (a b : Int) : RulSem.Math.min a b = RulSem.Math.min b a := by
  unfold RulSem.Math.min; split <;> split <;> omega

theorem least_step {s t : Table} {p q r : Poly} (hs : Sorted s) (h : least s p q = some (t, r)) :
    Extends s t ∧ Sorted t ∧ t.meanings = s.meanings ∧
      ∀ w ν, Models t w ν → worth ν r = RulSem.Math.min (worth ν p) (worth ν q) := by
  have gap := fun ν => worth_merge ν q (polyScale (-1) p)
  simp only [worth_scale] at gap
  unfold least at h
  split at h
  · rename_i hg
    simp only [Option.some.injEq, Prod.mk.injEq] at h
    obtain ⟨rfl, rfl⟩ := h
    refine ⟨Extends.refl _, hs, rfl, fun w ν _ => ?_⟩
    have := gap ν
    rw [hg, worth_nil] at this
    unfold RulSem.Math.min; split <;> omega
  · rename_i c hg
    simp only [Option.some.injEq, Prod.mk.injEq] at h
    obtain ⟨rfl, rfl⟩ := h
    refine ⟨Extends.refl _, hs, rfl, fun w ν _ => ?_⟩
    have := gap ν
    rw [hg, worth_cons, worth_nil, factors_nil] at this
    unfold RulSem.Math.min; split <;> split <;> omega
  · obtain ⟨h1, h2, h3, h4⟩ := intern_step hs h
    refine ⟨h1, h2, h3, fun w ν hm => ?_⟩
    rw [h4 w ν hm]
    split
    · exact math_min_comm _ _
    · rfl

def Looks (F : File) (look : Table → Name → Option (Table × Poly)) : Prop :=
  ∀ s x t p, Good F s → look s x = some (t, p) → Makes F s t p fun w => w.val x

theorem sum_makes {F : File} {look : Table → Name → Option (Table × Poly)} (hl : Looks F look)
    (ts : List (Name × Int)) (s t : Table) (p : Poly) (hs : Good F s) (h : sumOf look s ts = some (t, p)) :
    Makes F s t p fun w => weigh w.val ts := by
  induction ts generalizing s t p with
  | nil =>
    simp only [sumOf, Option.some.injEq, Prod.mk.injEq] at h
    obtain ⟨rfl, rfl⟩ := h
    exact ⟨Extends.refl _, hs, fun _ _ _ _ => rfl⟩
  | cons c rest ih =>
    obtain ⟨x, c⟩ := c
    simp only [sumOf, Option.bind_eq_bind, Option.bind_eq_some_iff, Option.some.injEq, Prod.mk.injEq] at h
    obtain ⟨⟨s1, p1⟩, h1, ⟨s2, p2⟩, h2, rfl, rfl⟩ := h
    have m1 := hl _ _ _ _ hs h1
    have m2 := ih _ _ _ m1.good h2
    refine ⟨m1.extends_.trans m2.extends_, m2.good, fun w ν hw hν => ?_⟩
    rw [worth_merge, worth_scale, m1.worth w ν hw (hν.before m2.extends_), m2.worth w ν hw hν, weigh_cons]

theorem form_makes {F : File} {look : Table → Name → Option (Table × Poly)} (hl : Looks F look) {s t : Table}
    {f : Lin} {p : Poly} (hs : Good F s) (h : formOf look s f = some (t, p)) : Makes F s t p fun w => eval w.val f := by
  simp only [formOf, Option.bind_eq_bind, Option.bind_eq_some_iff, Option.some.injEq, Prod.mk.injEq] at h
  obtain ⟨⟨s1, p1⟩, h1, q, h2, rfl, rfl⟩ := h
  have m := sum_makes hl _ _ _ _ hs h1
  refine ⟨m.extends_, m.good, fun w ν hw hν => ?_⟩
  rw [← capped_some h2, worth_merge, worth_constant, m.worth w ν hw hν, eval_eq]; ring

theorem atom_makes {F : File} {s t : Table} {a : Atom} {p : Poly} (hs : Good F s) (h : intern s a = some (t, p)) :
    Extends s t ∧ Good F t ∧ ∀ w ν, Models t w ν → worth ν p = Atom.value w ν a := by
  obtain ⟨h1, h2, h3, h4⟩ := intern_step hs.sorted h
  exact ⟨h1, good_extends hs h1 h2 h3, h4⟩

theorem new_makes {F : File} {look : Table → Name → Option (Table × Poly)} (hl : Looks F look) {s t : Table}
    {x : Name} {p : Poly} (hs : Good F s) (h : newMeaning F look s x = some (t, p)) :
    Makes F s t p fun w => w.val x := by
  unfold newMeaning at h
  split at h
  · rename_i a b hm
    simp only [Option.bind_eq_bind, Option.bind_eq_some_iff, Option.some.injEq, Prod.mk.injEq] at h
    obtain ⟨⟨s1, p1⟩, h1, ⟨s2, p2⟩, h2, r, h3, rfl, rfl⟩ := h
    have m1 := hl _ _ _ _ hs h1
    have m2 := hl _ _ _ _ m1.good h2
    refine ⟨m1.extends_.trans m2.extends_, m2.good, fun w ν hw hν => ?_⟩
    rw [times_worth ν h3, m1.worth w ν hw (hν.before m2.extends_), m2.worth w ν hw hν, meaning_value hw hm]
    rfl
  · rename_i f argument hm
    simp only [Option.bind_eq_bind, Option.bind_eq_some_iff] at h
    obtain ⟨⟨s1, p1⟩, h1, h2⟩ := h
    have m1 := form_makes hl hs h1
    obtain ⟨e, g, v⟩ := atom_makes m1.good h2
    refine ⟨m1.extends_.trans e, g, fun w ν hw hν => ?_⟩
    rw [v w ν hν, meaning_value hw hm]
    simp only [Atom.value, Meaning.value, m1.worth w ν hw (hν.before e)]
  · rename_i argument hm
    simp only [Option.bind_eq_bind, Option.bind_eq_some_iff] at h
    obtain ⟨⟨s1, p1⟩, h1, h2⟩ := h
    have m1 := form_makes hl hs h1
    obtain ⟨e, g, v⟩ := atom_makes m1.good h2
    refine ⟨m1.extends_.trans e, g, fun w ν hw hν => ?_⟩
    rw [v w ν hν, meaning_value hw hm]
    simp only [Atom.value, Meaning.value, m1.worth w ν hw (hν.before e)]
  · rename_i a b hm
    simp only [Option.bind_eq_bind, Option.bind_eq_some_iff] at h
    obtain ⟨⟨s1, p1⟩, h1, ⟨s2, p2⟩, h2, h3⟩ := h
    have m1 := form_makes hl hs h1
    have m2 := form_makes hl m1.good h2
    obtain ⟨e, g, g', v⟩ := least_step m2.good.sorted h3
    refine ⟨(m1.extends_.trans m2.extends_).trans e, good_extends m2.good e g g', fun w ν hw hν => ?_⟩
    rw [v w ν hν, meaning_value hw hm]
    simp only [Meaning.value, m1.worth w ν hw (hν.before (m2.extends_.trans e)), m2.worth w ν hw (hν.before e)]
  · obtain ⟨e, g, v⟩ := atom_makes hs h
    exact ⟨e, g, fun w ν _ hν => v w ν hν⟩

theorem name_makes (F : File) (fuel : Nat) : Looks F (nameForm F fuel) := by
  induction fuel with
  | zero => intro s x t p _ h; simp [nameForm] at h
  | succ fuel ih =>
    intro s x t p hs h
    unfold nameForm at h
    split at h
    · rename_i q hq
      simp only [Option.some.injEq, Prod.mk.injEq] at h
      obtain ⟨rfl, rfl⟩ := h
      exact ⟨Extends.refl _, hs, fun w ν hw hν => hs.meanings x q hq w ν hw hν⟩
    · simp only [Option.bind_eq_bind, Option.bind_eq_some_iff, Option.some.injEq, Prod.mk.injEq] at h
      obtain ⟨⟨s1, p1⟩, h1, rfl, rfl⟩ := h
      have m := new_makes ih hs h1
      refine ⟨m.extends_, ⟨⟨m.good.sorted.small, m.good.sorted.names, m.good.sorted.own⟩, ?_⟩, m.worth⟩
      intro y q hy w ν hw hν
      simp only [Std.HashMap.getElem?_insert] at hy
      split at hy
      · rename_i hxy
        simp only [beq_iff_eq] at hxy
        simp only [Option.some.injEq] at hy
        subst hxy hy
        exact m.worth w ν hw hν
      · exact m.good.meanings y q hy w ν hw hν

theorem normal_makes {F : File} {s t : Table} {f : Lin} {p : Poly} (hs : Good F s) (h : normal F s f = some (t, p)) :
    Makes F s t p fun w => eval w.val f :=
  form_makes (name_makes F F.size) hs h

theorem good_empty (F : File) : Good F {} := by
  refine ⟨⟨?_, ?_, ?_⟩, ?_⟩ <;> intro i <;> simp

theorem normal_sound (F : File) (f g : Lin) (s t : Table) (p : Poly) (hf : normal F {} f = some (s, p))
    (hg : normal F s g = some (t, p)) : ∀ w, Fits F w → eval w.val f = eval w.val g := by
  intro w hw
  have m1 := normal_makes (good_empty F) hf
  have m2 := normal_makes m1.good hg
  obtain ⟨ν, hν⟩ := model_exists m2.good.sorted w
  rw [← m1.worth w ν hw (hν.before m2.extends_), m2.worth w ν hw hν]

end RulSem.CrossChecker.Proof
