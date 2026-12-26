import RulSem.CrossCheckerSem
import Mathlib.Tactic.Linarith
import Mathlib.Tactic.Ring

namespace RulSem.CrossChecker.Proof

variable (ρ : Name → Int)

def weigh (ts : List (Name × Int)) : Int := (ts.map fun t => t.2 * ρ t.1).sum

@[simp] theorem weigh_nil : weigh ρ [] = 0 := rfl

@[simp] theorem weigh_cons (t : Name × Int) (ts : List (Name × Int)) :
    weigh ρ (t :: ts) = t.2 * ρ t.1 + weigh ρ ts := by simp [weigh]

theorem eval_eq (f : Lin) : eval ρ f = weigh ρ f.terms + f.const := rfl

theorem weigh_merge (p q : List (Name × Int)) : weigh ρ (merge p q) = weigh ρ p + weigh ρ q := by
  induction p, q using merge.induct with
  | case1 q => simp [merge]
  | case2 p h => cases p <;> simp [merge]
  | case3 a p x b q h ih =>
    rw [merge, ite_eq_left rfl, ite_eq_left h, ih]
    have : a * ρ x + b * ρ x = 0 := by rw [← add_mul, h, zero_mul]
    simp only [weigh_cons]; linarith
  | case4 a p x b q h ih =>
    rw [merge, ite_eq_left rfl, ite_eq_right h]
    simp only [weigh_cons, ih]; ring
  | case5 x a p y b q h1 h2 ih =>
    rw [merge, ite_eq_right h1, ite_eq_left h2]
    simp only [weigh_cons, ih]; ring
  | case6 x a p y b q h1 h2 ih =>
    rw [merge, ite_eq_right h1, ite_eq_right h2]
    simp only [weigh_cons, ih]; ring

@[simp] theorem eval_number (c : Int) : eval ρ (number c) = c := by simp [eval, number]

@[simp] theorem eval_single (x : Name) : eval ρ (single x) = ρ x := by simp [eval, single]

@[simp] theorem eval_add (f g : Lin) : eval ρ (add f g) = eval ρ f + eval ρ g := by
  simp only [eval_eq, add, weigh_merge]; ring

theorem weigh_scaled (c : Int) (ts : List (Name × Int)) :
    weigh ρ (ts.map fun t => (t.1, c * t.2)) = c * weigh ρ ts := by
  induction ts with
  | nil => simp
  | cons t ts ih => simp only [List.map_cons, weigh_cons, ih]; ring

@[simp] theorem eval_scaled (c : Int) (f : Lin) : eval ρ (scaled c f) = c * eval ρ f := by
  unfold scaled
  split
  · simp_all
  · simp only [eval_eq, weigh_scaled]; ring

@[simp] theorem eval_sub (f g : Lin) : eval ρ (sub f g) = eval ρ f - eval ρ g := by
  simp only [sub, eval_add, eval_scaled]; ring

@[simp] theorem eval_negated (f : Lin) : eval ρ (negated f) = -1 - eval ρ f := by simp [negated]

theorem weigh_split (x : Name) (ts : List (Name × Int)) :
    weigh ρ ts = ((ts.filter fun t => t.1 = x).map (·.2)).sum * ρ x + weigh ρ (ts.filter fun t => ¬ t.1 = x) := by
  induction ts with
  | nil => simp
  | cons t ts ih =>
    by_cases h : t.1 = x
    · simp only [weigh_cons, List.filter_cons, h, decide_true, ite_true, not_true_eq_false, decide_false,
        List.map_cons, List.sum_cons, ih]
      simp only [Bool.false_eq_true, ite_false]
      ring
    · simp only [weigh_cons, List.filter_cons, h, decide_false, not_false_eq_true, decide_true, ite_true, ih]
      simp only [Bool.false_eq_true, ite_false]
      ring

theorem eval_split (f : Lin) (x : Name) : eval ρ f = factorOf f x * ρ x + eval ρ (without f x) := by
  simp only [eval_eq, factorOf, without]
  rw [weigh_split ρ x f.terms]; ring

theorem eval_replaced (f : Lin) (x : Name) (new : Lin) :
    eval ρ (replaced f x new) = factorOf f x * eval ρ new + eval ρ (without f x) := by
  simp only [replaced, eval_add, eval_scaled]; ring

theorem weigh_congr {ρ σ : Name → Int} (ts : List (Name × Int)) (h : ∀ y ∈ ts.map (·.1), ρ y = σ y) :
    weigh ρ ts = weigh σ ts := by
  induction ts with
  | nil => rfl
  | cons t ts ih =>
    simp only [List.map_cons, List.mem_cons, forall_eq_or_imp] at h
    simp only [weigh_cons, h.1, ih h.2]

theorem eval_congr {ρ σ : Name → Int} (f : Lin) (h : ∀ y ∈ f.names, ρ y = σ y) : eval ρ f = eval σ f := by
  simp only [eval_eq, weigh_congr f.terms h]

theorem names_without {f : Lin} {x y : Name} (h : y ∈ (without f x).names) : y ∈ f.names ∧ y ≠ x := by
  simp only [Lin.names, without, List.mem_map, List.mem_filter, decide_eq_true_eq] at h ⊢
  obtain ⟨t, ⟨h1, h2⟩, rfl⟩ := h
  exact ⟨⟨t, h1, rfl⟩, h2⟩

theorem merge_names {p q : List (Name × Int)} {x : Name} (h : x ∈ (merge p q).map (·.1)) :
    x ∈ p.map (·.1) ∨ x ∈ q.map (·.1) := by
  induction p, q using merge.induct with
  | case1 q => simp_all [merge]
  | case2 p hp => cases p <;> simp_all [merge]
  | case3 y a p b q h' ih =>
    rw [merge, ite_eq_left rfl, ite_eq_left h'] at h
    have := ih h
    simp only [List.map_cons, List.mem_cons]; tauto
  | case4 y a p b q h' ih =>
    rw [merge, ite_eq_left rfl, ite_eq_right h'] at h
    simp only [List.map_cons, List.mem_cons] at h ⊢; tauto
  | case5 y a p z b q h1 h2 ih =>
    rw [merge, ite_eq_right h1, ite_eq_left h2] at h
    simp only [List.map_cons, List.mem_cons] at h ih ⊢; tauto
  | case6 y a p z b q h1 h2 ih =>
    rw [merge, ite_eq_right h1, ite_eq_right h2] at h
    simp only [List.map_cons, List.mem_cons] at h ih ⊢; tauto

theorem merge_keeps {p q : List (Name × Int)} {x : Name} (h : x ∈ p.map (·.1)) (h' : x ∉ q.map (·.1)) :
    x ∈ (merge p q).map (·.1) := by
  induction p, q using merge.induct with
  | case1 q => simp at h
  | case2 p hp => cases p <;> simp_all [merge]
  | case3 y a p b q hab ih =>
    rw [merge, ite_eq_left rfl, ite_eq_left hab]
    simp only [List.map_cons, List.mem_cons] at h h'; tauto
  | case4 y a p b q hab ih =>
    rw [merge, ite_eq_left rfl, ite_eq_right hab]
    simp only [List.map_cons, List.mem_cons] at h h' ⊢; tauto
  | case5 y a p z b q h1 h2 ih =>
    rw [merge, ite_eq_right h1, ite_eq_left h2]
    simp only [List.map_cons, List.mem_cons] at h h' ih ⊢; tauto
  | case6 y a p z b q h1 h2 ih =>
    rw [merge, ite_eq_right h1, ite_eq_right h2]
    simp only [List.map_cons, List.mem_cons] at h h' ih ⊢; tauto

theorem names_scaled {c : Int} {f : Lin} {x : Name} (h : x ∈ (scaled c f).names) : x ∈ f.names := by
  unfold scaled at h
  split at h
  · simp [number, Lin.names] at h
  · simpa [Lin.names] using h

theorem scaled_names {c : Int} {f : Lin} {x : Name} (hc : c ≠ 0) (h : x ∈ f.names) : x ∈ (scaled c f).names := by
  unfold scaled
  rw [ite_eq_right hc]
  simpa [Lin.names] using h

theorem names_sub {f g : Lin} {x : Name} (h : x ∈ (sub f g).names) : x ∈ f.names ∨ x ∈ g.names := by
  rcases merge_names h with h | h
  · exact .inl h
  · exact .inr (names_scaled h)

theorem sub_keeps {f g : Lin} {x : Name} (h : x ∈ f.names) (h' : x ∉ g.names) : x ∈ (sub f g).names :=
  merge_keeps h fun hx => h' (names_scaled hx)

theorem divisor_pos (f : Lin) : 0 < divisor f := by
  unfold divisor; dsimp only; split <;> omega

theorem divides_all (ts : List (Name × Int)) (t : Name × Int) (h : t ∈ ts) :
    ((ts.foldr (fun t d => Nat.gcd t.2.natAbs d) 0 : Nat) : Int) ∣ t.2 := by
  induction ts with
  | nil => simp at h
  | cons s ts ih =>
    simp only [List.foldr_cons]
    rcases List.mem_cons.1 h with rfl | h
    · exact Int.natCast_dvd.2 (Nat.gcd_dvd_left _ _)
    · exact (Int.natCast_dvd_natCast.2 (Nat.gcd_dvd_right _ _)).trans (ih h)

theorem divisor_divides (f : Lin) (t : Name × Int) (h : t ∈ f.terms) : (divisor f : Int) ∣ t.2 := by
  unfold divisor
  dsimp only
  split
  · simp
  · exact divides_all f.terms t h

theorem weigh_divided (d : Int) (ts : List (Name × Int)) (h : ∀ t ∈ ts, d ∣ t.2) :
    weigh ρ ts = d * weigh ρ (ts.map fun t => (t.1, t.2 / d)) := by
  induction ts with
  | nil => simp
  | cons t ts ih =>
    simp only [List.mem_cons, forall_eq_or_imp] at h
    simp only [List.map_cons, weigh_cons, ih h.2]
    have := Int.mul_ediv_cancel' h.1
    calc t.2 * ρ t.1 + _ = (d * (t.2 / d)) * ρ t.1 + _ := by rw [this]
      _ = _ := by ring

theorem eval_tightened (f : Lin) (h : 0 ≤ eval ρ f) : 0 ≤ eval ρ (tightened f) := by
  have hd : (0 : Int) < divisor f := by exact_mod_cast divisor_pos f
  have key : eval ρ (tightened f) = eval ρ f / divisor f := by
    rw [eval_eq, eval_eq, weigh_divided ρ (divisor f) f.terms (divisor_divides f)]
    rw [add_comm (_ * _), Int.add_mul_ediv_left _ _ hd.ne']
    simp only [tightened]; ring
  rw [key]
  exact Int.ediv_nonneg h hd.le

theorem eval_combined (cert : List Nat) (atoms : List Lin) (h : ∀ f ∈ atoms, 0 ≤ eval ρ f) :
    0 ≤ eval ρ (combined cert atoms) := by
  induction cert generalizing atoms with
  | nil => simp [combined]
  | cons c cs ih =>
    cases atoms with
    | nil => simp [combined]
    | cons f fs =>
      simp only [List.mem_cons, forall_eq_or_imp] at h
      simp only [combined, eval_add, eval_scaled]
      have := ih fs h.2
      have := mul_nonneg (Int.natCast_nonneg c) h.1
      omega

theorem no_contradiction (cert : List Nat) (atoms : List Lin) (h : ∀ f ∈ atoms, 0 ≤ eval ρ f) :
    contradiction cert atoms = false := by
  by_contra hc
  simp only [Bool.not_eq_false, contradiction, Bool.and_eq_true, decide_eq_true_eq, List.isEmpty_iff] at hc
  obtain ⟨_, h1, h2⟩ := hc
  have := eval_combined ρ cert atoms h
  rw [eval_eq, h1] at this
  simp at this
  omega

theorem certified_sound (o : Obligation) (cert : List Nat) (extra last : List Lin)
    (ok : certified o cert extra last = true) (hyps : ∀ f ∈ o.facts, 0 ≤ eval ρ f)
    (h1 : ∀ f ∈ extra, 0 ≤ eval ρ f) (h2 : ∀ f ∈ last, 0 ≤ eval ρ f) : 0 ≤ eval ρ o.goal := by
  by_contra hg
  have := no_contradiction ρ cert (o.facts.map tightened ++ extra ++ [tightened (negated o.goal)] ++ last) (by
    intro f hf
    simp only [List.mem_append, List.mem_map, List.mem_singleton] at hf
    rcases hf with ((⟨g, hg, rfl⟩ | hf) | rfl) | hf
    · exact eval_tightened ρ g (hyps g hg)
    · exact h1 f hf
    · apply eval_tightened; rw [eval_negated]; omega
    · exact h2 f hf)
  simp only [certified] at ok
  rw [this] at ok
  exact absurd ok (by simp)

end RulSem.CrossChecker.Proof
