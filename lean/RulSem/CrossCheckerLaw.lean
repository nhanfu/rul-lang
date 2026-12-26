import RulSem.CrossCheckerRead

namespace RulSem.CrossChecker.Proof

theorem power_is_pow2 (F : File) (w : World) (fits : Fits F w) (name : Name)
    (h : ⟨name, 2, 0, 0, 1, 2⟩ ∈ F.specs) : ∀ k, 0 ≤ k → w.fn name k = RulSem.Math.pow2 k := by
  have hs := fits.specs _ h
  have both : ∀ n : Nat, w.fn name n = RulSem.Math.pow2 n ∧ w.fn name (n + 1) = RulSem.Math.pow2 (n + 1) := by
    intro n
    induction n with
    | zero => exact ⟨hs.zero, hs.one⟩
    | succ n ih =>
      refine ⟨by push_cast; exact ih.2, ?_⟩
      have := hs.step ((n : Int) + 1 + 1) (by omega)
      simp only [add_sub_cancel_right] at this
      push_cast
      rw [this, ih.2, RulSem.Math.pow2_succ _ (by omega : (0 : Int) ≤ n + 1)]
      ring
  intro k hk
  obtain ⟨n, rfl⟩ := Int.eq_ofNat_of_zero_le hk
  exact (both n).1

theorem r17_min_sound (F : File) (o : Obligation) (left : Bool) (direction : Nat) (m : Name)
    (h : o.rule = .r17min left direction m) (ok : judgeR17min F o left direction m = true) : Follows F o := by
  intro w fits hyps
  have hs : o.rule.scope = none := by simp [h, Rule.scope]
  simp only [GoalHolds, hs]
  unfold judgeR17min at ok
  split at ok
  · rename_i a b hm
    simp only [Bool.and_eq_true, decide_eq_true_eq, List.contains_iff_mem] at ok
    obtain ⟨hc, hg⟩ := ok
    have hc := hyps _ hc
    have hv := meaning_value fits hm
    simp only [Meaning.value, RulSem.Math.min] at hv
    rw [hg]
    cases left <;> simp only [Bool.false_eq_true, ite_true, ite_false, eval_sub] at hc ⊢ <;> split at hv <;> split <;>
      simp only [eval_sub, eval_single] <;> omega
  · simp at ok

theorem r17_nonneg_sound (F : File) (o : Obligation) (l : Name)
    (h : o.rule = .r17nonneg l) (ok : judgeR17nonneg F o l = true) : Follows F o := by
  intro w fits hyps
  have hs : o.rule.scope = none := by simp [h, Rule.scope]
  simp only [GoalHolds, hs]
  unfold judgeR17nonneg at ok
  split at ok
  · rename_i n hm
    simp only [Bool.and_eq_true, decide_eq_true_eq, List.contains_iff_mem] at ok
    have hc := hyps _ ok.1
    simp only [eval_sub, eval_number] at hc
    have hv := meaning_value fits hm
    simp only [Meaning.value] at hv
    rw [ok.2, eval_single, hv, fits.logs _ (by omega)]
    exact RulSem.Math.ilog2_nonneg _ (by omega)
  · simp at ok

theorem r17_power_sound (F : File) (o : Obligation) (above : Bool) (l p : Name)
    (h : o.rule = .r17power above l p) (ok : judgeR17power F o above l p = true) : Follows F o := by
  intro w fits hyps
  have hs : o.rule.scope = none := by simp [h, Rule.scope]
  simp only [GoalHolds, hs]
  unfold judgeR17power at ok
  split at ok
  · rename_i n f argument hm hp
    simp only [Bool.and_eq_true, decide_eq_true_eq, List.contains_iff_mem] at ok
    obtain ⟨⟨⟨hspec, harg⟩, hc⟩, hg⟩ := ok
    have hc := hyps _ hc
    simp only [eval_sub, eval_number] at hc
    have hv := meaning_value fits hm
    simp only [Meaning.value] at hv
    rw [fits.logs _ (by omega)] at hv
    have h0 := RulSem.Math.ilog2_nonneg (eval w.val n) (by omega)
    have hpow := power_is_pow2 F w fits f (spec_some hspec).1
    have hval := app_value fits hp
    rw [harg, eval_add, eval_single, eval_number, hv] at hval
    rw [hg]
    cases above
    · simp only [Bool.false_eq_true, ite_false, add_zero] at hval ⊢
      rw [hpow _ h0] at hval
      have := RulSem.Math.pow2_ilog2_le (eval w.val n) (by omega)
      rw [eval_sub, eval_single]; omega
    · simp only [ite_true] at hval ⊢
      rw [hpow _ (by omega)] at hval
      have := RulSem.Math.lt_pow2_ilog2 (eval w.val n) (by omega)
      rw [eval_negated, eval_sub, eval_single]; omega
  · simp at ok

theorem laws_from {F : File} {done : Done} (before : DoneSound F done) {w : World} (fits : Fits F w)
    (hyps : List (Tag × Lin)) (usable : List Lin) (ok : lawsFrom done hyps usable = true)
    (known : ∀ f ∈ usable, 0 ≤ eval w.val f) : ∀ h ∈ hyps, h.1 = .law → 0 ≤ eval w.val h.2 := by
  induction hyps generalizing usable with
  | nil => simp
  | cons h rest ih =>
    obtain ⟨tag, f⟩ := h
    simp only [lawsFrom] at ok
    split at ok
    · rename_i ht
      simp only [Bool.and_eq_true, List.any_eq_true] at ok
      obtain ⟨⟨i, _, hi⟩, hrest⟩ := ok
      have hf : 0 ≤ eval w.val f := by
        unfold shows at hi
        split at hi
        · rename_i other hb
          simp only [Bool.and_eq_true, decide_eq_true_eq, List.all_eq_true, List.contains_iff_mem] at hi
          rw [← hi.1]
          refine accepted_body before hb fits fun g hg => known g (hi.2 g ?_)
          simp only [Obligation.needed, List.mem_map, List.mem_filter] at hg
          obtain ⟨p, ⟨hp, _⟩, rfl⟩ := hg
          exact List.mem_map_of_mem hp
        · simp at hi
      intro p hp htag
      rcases List.mem_cons.1 hp with rfl | hp
      · exact hf
      · exact ih _ hrest (by simpa using ⟨hf, known⟩) p hp htag
    · rename_i ht
      intro p hp htag
      rcases List.mem_cons.1 hp with rfl | hp
      · exact absurd htag ht
      · exact ih _ ok known p hp htag

theorem laws_sound (F : File) (done : Done) (o : Obligation) (w : World) (before : DoneSound F done)
    (ok : lawsSupported done o = true) (fits : Fits F w) (others : ∀ f ∈ o.given, 0 ≤ eval w.val f) :
    ∀ h ∈ o.hyps, h.1 ≠ .cell → 0 ≤ eval w.val h.2 := by
  intro h hh hc
  by_cases hl : h.1 = .law
  · exact laws_from before fits o.hyps o.given ok others h hh hl
  · exact others h.2 (mem_given.2 ⟨h, hh, ⟨hc, hl⟩, rfl⟩)

end RulSem.CrossChecker.Proof
