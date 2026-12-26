import RulSem.CrossCheckerParts

namespace RulSem.CrossChecker.Proof

theorem plain {F : File} {o : Obligation} {w : World} (h : o.rule.scope = none) (g : 0 ≤ eval w.val o.goal) :
    GoalHolds F o w := by
  simpa only [GoalHolds, h] using g

theorem ranged {F : File} {o : Obligation} {w : World} {x : Name} {bound : Option Lin}
    (h : o.rule.scope = some (x, bound))
    (g : ∀ t w', 0 ≤ t → (∀ hi, bound = some hi → t < eval w.val hi) → Alters F w w' x t → 0 ≤ eval w'.val o.goal) :
    GoalHolds F o w := by
  simpa only [GoalHolds, h] using g

theorem facts_same {F : File} (declared : declaredTogether F = true) {w w' : World} (fits : Fits F w) {x : Name}
    {t : Int} (ha : Alters F w w' x t) {depends : Node → Bool} (hc : closed F x depends = true) {o : Obligation}
    (hfree : o.facts.all (free depends) = true) (hyps : ∀ f ∈ o.facts, 0 ≤ eval w.val f) :
    ∀ f ∈ o.facts, 0 ≤ eval w'.val f := by
  intro f hf
  rw [free_same declared fits ha hc (List.all_eq_true.1 hfree f hf)]
  exact hyps f hf

theorem climb {F : File} (declared : declaredTogether F = true) {w : World} (fits : Fits F w) {x : Name}
    (hx : Undeclared F x) (P : World → Prop)
    (zero : ∀ w', Alters F w w' x 0 → P w')
    (step : ∀ (n : Nat) (w' next : World), Alters F w w' x n → Alters F w next x (n + 1) → P w' → P next) :
    ∀ (n : Nat) (w' : World), Alters F w w' x n → P w' := by
  intro n
  induction n with
  | zero => intro w' ha; exact zero w' (by simpa using ha)
  | succ n ih =>
    intro next ha
    obtain ⟨w', hw'⟩ := alter F declared w fits x hx n
    exact step n w' next hw' (by simpa using ha) (ih w' hw')

theorem alters_between {F : File} {w a b : World} {x : Name} {s t : Int} (ha : Alters F w a x s)
    (hb : Alters F w b x t) : Alters F a b x t where
  fits := hb.fits
  new := hb.new
  names y hy hyx := by rw [hb.names y hy hyx, ha.names y hy hyx]
  states r v h := by rw [hb.states r v h, ha.states r v h]
  fn := by rw [hb.fn, ha.fn]
  log := by rw [hb.log, ha.log]

theorem r3_sound (F : File) (done : Done) (o : Obligation) (x : Name) (b s : Nat)
    (declared : declaredTogether F = true) (before : DoneSound F done)
    (h : o.rule = .r3 x b s) (ok : judgeR3 F done o x b s = true) : Follows F o := by
  intro w fits hyps
  refine ranged (x := x) (bound := none) (by simp [h, Rule.scope]) ?_
  simp only [judgeR3, Bool.and_eq_true] at ok
  obtain ⟨⟨⟨hc, hfree⟩, hrest⟩, ok⟩ := ok
  split at ok
  · rename_i base step hb hs
    simp only [Bool.and_eq_true, decide_eq_true_eq] at ok
    obtain ⟨⟨⟨h1, h2⟩, h3⟩, h4⟩ := ok
    have rest : ∀ {t w'}, Alters F w w' x t → eval w'.val (without o.goal x) = eval w.val (without o.goal x) :=
      fun ha => free_same declared fits ha hc hrest
    intro t w' ht _ ha
    obtain ⟨n, rfl⟩ := Int.eq_ofNat_of_zero_le ht
    refine climb declared fits (closed_parts hc).1 (fun u => 0 ≤ eval u.val o.goal) ?_ ?_ n w' ha
    · intro u hu
      have := accepted_body before hb hu.fits fun f hf =>
        facts_same declared fits hu hc hfree hyps f (inherited_facts h3 f hf)
      rw [h1] at this
      rw [eval_split u.val o.goal x, hu.new]; omega
    · intro n u next hu hnext ih
      have := accepted_body before hs hu.fits (by
        intro f hf
        rcases List.mem_cons.1 (exactly_facts h4 f hf) with rfl | hf
        · exact ih
        rcases List.mem_cons.1 hf with rfl | hf
        · rw [eval_single, hu.new]; omega
        · exact facts_same declared fits hu hc hfree hyps f hf)
      rw [h2, eval_add, eval_number, eval_split u.val o.goal x, hu.new, rest hu] at this
      rw [eval_split next.val o.goal x, hnext.new, rest hnext]
      linarith [mul_add (factorOf o.goal x) (n : Int) 1]
  · simp at ok

theorem r3_pair_sound (F : File) (done : Done) (o : Obligation) (x : Name) (partner : Lin) (b s pb ps : Nat)
    (declared : declaredTogether F = true) (before : DoneSound F done)
    (h : o.rule = .r3pair x partner b s pb ps) (ok : judgeR3pair F done o x partner b s pb ps = true) :
    Follows F o := by
  intro w fits hyps
  refine ranged (x := x) (bound := none) (by simp [h, Rule.scope]) ?_
  simp only [judgeR3pair, Bool.and_eq_true] at ok
  obtain ⟨⟨⟨⟨hc, hfree⟩, hg⟩, hp⟩, ok⟩ := ok
  split at ok
  · rename_i base step partnerBase partnerStep hb hs hpb hps
    simp only [Bool.and_eq_true, decide_eq_true_eq] at ok
    obtain ⟨⟨⟨⟨⟨⟨⟨h1, h2⟩, h3⟩, h4⟩, h5⟩, h6⟩, h7⟩, h8⟩ := ok
    intro t w' ht _ ha
    obtain ⟨n, rfl⟩ := Int.eq_ofNat_of_zero_le ht
    refine (climb declared fits (closed_parts hc).1
      (fun u => 0 ≤ eval u.val o.goal ∧ 0 ≤ eval u.val partner) ?_ ?_ n w' ha).1
    · intro u hu
      have self : Alters F u u x (eval u.val (number 0)) := by
        have := alters_self F u hu.fits x
        rwa [hu.new] at this
      have facts := facts_same declared fits hu hc hfree hyps
      have g1 := accepted_body before hb hu.fits fun f hf => facts f (inherited_facts h5 f hf)
      have g2 := accepted_body before hpb hu.fits fun f hf => facts f (inherited_facts h6 f hf)
      rw [substituted_value declared hu.fits self hc hg h1.symm] at g1
      rw [substituted_value declared hu.fits self hc hp h2.symm] at g2
      exact ⟨g1, g2⟩
    · intro n u next hu hnext ih
      have move : Alters F u next x (eval u.val (add (single x) (number 1))) := by
        rw [eval_add, eval_single, eval_number, hu.new]
        exact alters_between hu hnext
      have facts : ∀ f ∈ o.goal :: partner :: single x :: o.facts, 0 ≤ eval u.val f := by
        intro f hf
        rcases List.mem_cons.1 hf with rfl | hf
        · exact ih.1
        rcases List.mem_cons.1 hf with rfl | hf
        · exact ih.2
        rcases List.mem_cons.1 hf with rfl | hf
        · rw [eval_single, hu.new]; omega
        · exact facts_same declared fits hu hc hfree hyps f hf
      have g1 := accepted_body before hs hu.fits fun f hf => facts f (exactly_facts h7 f hf)
      have g2 := accepted_body before hps hu.fits fun f hf => facts f (exactly_facts h8 f hf)
      rw [substituted_value declared hu.fits move hc hg h3.symm] at g1
      rw [substituted_value declared hu.fits move hc hp h4.symm] at g2
      exact ⟨g1, g2⟩
  · simp at ok

theorem r4_sound (F : File) (done : Done) (o : Obligation) (x : Name) (bound : Lin) (b : Nat)
    (declared : declaredTogether F = true) (before : DoneSound F done)
    (h : o.rule = .r4 x bound b) (ok : judgeR4 F done o x bound b = true) : Follows F o := by
  intro w fits hyps
  refine ranged (x := x) (bound := some bound) (by simp [h, Rule.scope]) ?_
  simp only [judgeR4, Bool.and_eq_true] at ok
  obtain ⟨⟨⟨hc, hfree⟩, hb⟩, ok⟩ := ok
  split at ok
  · rename_i body hbody
    simp only [Bool.and_eq_true, decide_eq_true_eq] at ok
    intro t w' ht hlt ha
    have hlt := hlt bound rfl
    rw [← ok.1]
    refine accepted_body before hbody ha.fits ?_
    intro f hf
    rcases List.mem_cons.1 (exactly_facts ok.2 f hf) with rfl | hf
    · rw [eval_single, ha.new]; exact ht
    rcases List.mem_cons.1 hf with rfl | hf
    · simp only [eval_sub, eval_number, eval_single, ha.new, free_same declared fits ha hc hb]; omega
    · exact facts_same declared fits ha hc hfree hyps f hf
  · simp at ok

theorem r11_sound (F : File) (done : Done) (o : Obligation) (x : Name) (b : Nat) (value : Lin)
    (declared : declaredTogether F = true) (before : DoneSound F done)
    (h : o.rule = .r11 x b value) (ok : judgeR11 F done o x b value = true) : Follows F o := by
  intro w fits hyps
  refine plain (by simp [h, Rule.scope]) ?_
  unfold judgeR11 at ok
  split at ok
  · simp at ok
  rename_i body hbody
  split at ok
  · simp at ok
  rename_i y bound hscope
  simp only [Bool.and_eq_true, decide_eq_true_eq] at ok
  obtain ⟨⟨⟨⟨⟨⟨⟨⟨⟨rfl, hc⟩, _⟩, _⟩, hvalue⟩, hbound⟩, hin⟩, happs⟩, _⟩, hgoal⟩ := ok
  obtain ⟨w', ha⟩ := alter F declared w fits y (closed_parts hc).1 (eval w.val value)
  rw [substituted_value declared fits ha hc happs hgoal.symm]
  have hbody' := before.claims b body hbody w fits fun f hf =>
    hyps f (inherited_facts hin f (given_needed hf))
  simp only [GoalHolds, hscope] at hbody'
  refine hbody' _ w' (hyps value (by simpa using hvalue)) ?_ ha
  rintro hi rfl
  have := hyps _ (List.contains_iff_mem.1 hbound)
  simp only [eval_sub, eval_number] at this
  omega

end RulSem.CrossChecker.Proof
