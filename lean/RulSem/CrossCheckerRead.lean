import RulSem.CrossCheckerParts

namespace RulSem.CrossChecker.Proof

theorem pair_parts {F : File} {old new : Name} {r : ReadPair} (h : readPair F old new = some r) :
    ∃ region before, F.meaning? old = some (.cell region before r.place) ∧
      F.meaning? new = some (.cell region (before + 1) r.place) ∧
      r.store ∈ F.stores ∧ r.store.region = region ∧ r.store.before = before := by
  unfold readPair at h
  split at h
  · rename_i region before place region' after place' h1 h2
    split at h
    · rename_i hc
      obtain ⟨rfl, rfl, rfl⟩ := hc
      simp only [Option.map_eq_some_iff] at h
      obtain ⟨s, hs, rfl⟩ := h
      have := List.find?_some hs
      simp only [decide_eq_true_eq] at this
      exact ⟨region, before, h1, h2, List.mem_of_find?_eq_some hs, this.1, this.2⟩
    · simp at h
  · simp at h

theorem directed_value {ρ : Name → Int} (direction : Nat) {claim : Lin} (h : eval ρ claim = 0) :
    eval ρ (directed direction claim) = 0 := by
  unfold directed; split <;> simp [h]

theorem read_value {F : File} {w : World} (fits : Fits F w) {case : Nat} {old new : Name} {r : ReadPair}
    (h : readPair F old new = some r) (hcase : case ≤ 2) (hc : constantCase case r.place r.store.index = true)
    (facts : ∀ f ∈ caseFacts case r.place r.store.index, 0 ≤ eval w.val f) :
    eval w.val (sub (single new) (if case = 2 then r.store.value else single old)) = 0 := by
  obtain ⟨region, before, h1, h2, h3, h4, h5⟩ := pair_parts h
  have hold := meaning_value fits h1
  have hnew := meaning_value fits h2
  have hs := fits.stores r.store h3 (eval w.val r.place)
  rw [h4, h5] at hs
  simp only [Meaning.value] at hold hnew
  have key : if case = 2 then eval w.val r.place = eval w.val r.store.index
      else eval w.val r.place ≠ eval w.val r.store.index := by
    by_cases ht : r.store.index.terms = []
    · simp only [constantCase, ite_eq_left ht, Bool.and_eq_true, decide_eq_true_eq] at hc
      rw [eval_constant _ ht, eval_constant _ hc.1]
      have := hc.2
      split at this
      · subst this; simp; omega
      · split at this
        · subst this; simp; omega
        · subst this; simp; omega
    · simp only [caseFacts, ite_eq_right ht] at facts
      obtain rfl | rfl | rfl : case = 0 ∨ case = 1 ∨ case = 2 := by omega
      · simp at facts ⊢; omega
      · simp at facts ⊢; omega
      · simp at facts ⊢; omega
  rw [eval_sub, eval_single, hnew, hs]
  split at key
  · rename_i h2
    simp [h2, key]
  · rename_i h2
    simp [h2, key, hold]

theorem r14_value {F : File} {w : World} (fits : Fits F w) {o : Obligation} {case direction : Nat} {old new : Name}
    (ok : judgeR14 F o case direction old new = true)
    (facts : ∀ r, readPair F old new = some r → ∀ f ∈ caseFacts case r.place r.store.index, 0 ≤ eval w.val f) :
    eval w.val o.goal = 0 := by
  unfold judgeR14 at ok
  split at ok
  · simp at ok
  · rename_i r hr
    simp only [Bool.and_eq_true, decide_eq_true_eq] at ok
    rw [ok.2]
    exact directed_value _ (read_value fits hr ok.1.1.1 ok.1.1.2 (facts r hr))

theorem r14_sound (F : File) (o : Obligation) (case direction : Nat) (old new : Name)
    (h : o.rule = .r14 case direction old new) (ok : judgeR14 F o case direction old new = true) : Follows F o := by
  intro w fits hyps
  have : o.rule.scope = none := by simp [h, Rule.scope]
  simp only [GoalHolds, this]
  refine (r14_value fits ok ?_).ge
  intro r hr f hf
  simp only [judgeR14, hr, Bool.and_eq_true, List.all_eq_true, List.contains_iff_mem] at ok
  exact hyps f (ok.1.2 f hf)

theorem sum_value {F : File} {w : World} (fits : Fits F w) (region : Name) (version count : Nat) (total : Lin)
    (h : sumOfReads F region version count = some total) :
    eval w.val total = ((List.range count).map fun (j : Nat) => w.mem region version j).sum := by
  induction count generalizing total with
  | zero =>
    simp only [sumOfReads, Option.some.injEq] at h
    subst h; simp
  | succ n ih =>
    simp only [sumOfReads, Option.bind_eq_bind, Option.bind_eq_some_iff, Option.some.injEq] at h
    obtain ⟨head, hh, read, hr, rfl⟩ := h
    obtain ⟨d, hd, rfl, hm⟩ := named_some hr
    simp only [decide_eq_true_eq] at hm
    rw [eval_add, ih head hh, eval_single, fits.decls d hd, hm, List.range_succ]
    simp [Meaning.value]

theorem r15_value {F : File} {w : World} (fits : Fits F w) {o : Obligation} {direction : Nat} {sum : Name}
    (ok : judgeR15 F o direction sum = true) : eval w.val o.goal = 0 := by
  unfold judgeR15 at ok
  split at ok
  · rename_i region version count hm
    split at ok
    · rename_i total ht
      simp only [decide_eq_true_eq] at ok
      rw [ok]
      apply directed_value
      rw [eval_sub, eval_single, meaning_value fits hm, sum_value fits _ _ _ _ ht]
      simp [Meaning.value]
    · simp at ok
  · simp at ok

theorem r15_sound (F : File) (o : Obligation) (direction : Nat) (sum : Name)
    (h : o.rule = .r15 direction sum) (ok : judgeR15 F o direction sum = true) : Follows F o := by
  intro w fits _
  have : o.rule.scope = none := by simp [h, Rule.scope]
  simp only [GoalHolds, this]
  exact (r15_value fits ok).ge

theorem case_names {case : Nat} {place index f : Lin} (hf : f ∈ caseFacts case place index) {x : Name}
    (hx : x ∈ f.names) : x ∈ place.names ∨ x ∈ index.names := by
  have none : ∀ c, x ∉ (number c).names := by simp [number, Lin.names]
  unfold caseFacts at hf
  split at hf
  · simp at hf
  split at hf
  · simp only [List.mem_singleton] at hf
    subst hf
    exact (names_sub ((names_sub hx).resolve_right (none 1))).symm
  split at hf
  · simp only [List.mem_singleton] at hf
    subst hf
    exact names_sub ((names_sub hx).resolve_right (none 1))
  · simp only [List.mem_cons, List.not_mem_nil, or_false] at hf
    rcases hf with rfl | rfl
    · exact names_sub hx
    · exact (names_sub hx).symm

theorem goal_names {F : File} {rank : Node → Nat} (ho : ordered F rank = true) {o : Obligation}
    {case direction : Nat} {old new : Name} (ok : judgeR14 F o case direction old new = true) :
    new ∈ o.goal.names ∧ ∃ r, readPair F old new = some r ∧
      ∀ f ∈ caseFacts case r.place r.store.index, ∀ x ∈ f.names, rank (.name x) < rank (.name new) := by
  unfold judgeR14 at ok
  split at ok
  · simp at ok
  rename_i r hr
  simp only [Bool.and_eq_true, decide_eq_true_eq] at ok
  obtain ⟨region, before, h1, h2, h3, rfl, rfl⟩ := pair_parts hr
  obtain ⟨d, hd, hname, hmeaning⟩ := meaning_some h2
  have uses : ∀ n ∈ (Meaning.cell r.store.region (r.store.before + 1) r.place).uses, rank n < rank (.name new) := by
    intro n hn
    rw [← hmeaning] at hn
    rw [← hname]
    exact ordered_name ho hd hn
  have state := uses (.state r.store.region (r.store.before + 1)) (by simp [Meaning.uses])
  have places : ∀ x ∈ r.place.names, rank (.name x) < rank (.name new) := fun x hx =>
    uses (.name x) (by simp only [Meaning.uses, List.mem_cons]; exact .inr (List.mem_map_of_mem hx))
  have stores : ∀ x, x ∈ r.store.index.names ∨ x ∈ r.store.value.names → rank (.name x) < rank (.name new) :=
    fun x hx => (ordered_state ho h3 (by
      simp only [Store.uses, List.mem_cons]
      exact .inr (List.mem_map_of_mem (List.mem_append.2 hx)))).trans state
  refine ⟨?_, r, hr, ?_⟩
  · have inside : new ∈ (sub (single new) (if case = 2 then r.store.value else single old)).names := by
      apply sub_keeps
      · simp [single, Lin.names]
      · split
        · intro hx; exact absurd (stores new (.inr hx)) (lt_irrefl _)
        · simp only [single, Lin.names, List.map_cons, List.map_nil, List.mem_singleton]
          rintro rfl
          rw [h1] at h2
          simp at h2
    rw [ok.2]
    unfold directed
    split
    · exact inside
    · exact scaled_names (by decide) inside
  · intro f hf x hx
    rcases case_names hf hx with h | h
    · exact places x h
    · exact stores x (.inl h)

theorem cells_sound (F : File) (done : Done) (o : Obligation) (w : World)
    (declared : declaredTogether F = true) (before : DoneSound F done)
    (ok : cellsSupported F done o = true) (fits : Fits F w)
    (others : ∀ h ∈ o.hyps, h.1 ≠ .cell → 0 ≤ eval w.val h.2) : ∀ f ∈ o.facts, 0 ≤ eval w.val f := by
  obtain ⟨_, _, _, rank, ho⟩ := declared_parts declared
  suffices ∀ n, ∀ f ∈ o.facts, (∀ x ∈ f.names, rank (.name x) < n) → 0 ≤ eval w.val f by
    intro f hf
    obtain ⟨top, ht⟩ := bounded rank (f.names.map .name)
    exact this top f hf fun x hx => ht _ (List.mem_map_of_mem hx)
  intro n
  induction n using Nat.strong_induction_on with
  | _ n ih =>
    intro f hf hn
    obtain ⟨h, hh, rfl⟩ := List.mem_map.1 hf
    by_cases htag : h.1 = .cell
    · simp only [cellsSupported, List.all_eq_true, Bool.or_eq_true, decide_eq_true_eq, List.any_eq_true,
        Bool.and_eq_true] at ok
      obtain ⟨read, hread, hgoal, hsupport⟩ := (ok h hh).resolve_left (by simp [htag])
      have judged := before.reads read hread
      unfold supports at hsupport
      unfold ReadJudged at judged
      rw [← hgoal]
      split at hsupport
      · rename_i case direction old new hrule
        simp only [hrule] at judged
        obtain ⟨hnew, r, hr, hsmall⟩ := goal_names ho judged
        rw [hr] at hsupport
        simp only [List.all_eq_true, List.contains_iff_mem] at hsupport
        refine (r14_value fits judged ?_).ge
        intro r' hr' g hg
        obtain rfl : r = r' := by rw [hr] at hr'; exact Option.some.inj hr'
        rw [hgoal] at hnew
        exact ih _ (hn new hnew) g (hsupport g hg) (hsmall g hg)
      · rename_i direction sum hrule
        simp only [hrule] at judged
        exact (r15_value fits judged).ge
      · simp at hsupport
    · exact others h hh htag

end RulSem.CrossChecker.Proof
