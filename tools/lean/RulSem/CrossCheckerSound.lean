import RulSem.CrossCheckerInduct
import RulSem.CrossCheckerLowerSound

namespace RulSem.CrossChecker.Proof

theorem r1_sound (F : File) (o : Obligation) (cert : List Nat)
    (h : o.rule = .r1 cert) (ok : judgeR1 o cert = true) : Follows F o := by
  intro w _ hyps
  exact plain (by simp [h, Rule.scope]) (certified_sound w.val o cert [] [] ok hyps (by simp) (by simp))

theorem r2_sound (F : File) (done : Done) (o : Obligation) (i j : Nat) (k : Int) (b : Nat)
    (before : DoneSound F done) (h : o.rule = .r2 i j k b) (ok : judgeR2 F done o i j k b = true) : Follows F o := by
  intro w fits hyps
  refine plain (by simp [h, Rule.scope]) ?_
  unfold judgeR2 at ok
  split at ok
  · rename_i x body hx hb
    simp only [Bool.and_eq_true, decide_eq_true_eq] at ok
    have zero := equality_zero hx hyps
    have goal := accepted_body before hb fits (inherited_or_image fits ok.2 zero hyps)
    have := congrArg (eval w.val) ok.1
    simp only [eval_sub, eval_scaled, eval_number, zero, mul_zero] at this
    omega
  · simp at ok

theorem r12_sound (F : File) (done : Done) (o : Obligation) (i j : Nat) (k : Int) (b : Nat)
    (before : DoneSound F done) (h : o.rule = .r12 i j k b) (ok : judgeR12 F done o i j k b = true) :
    Follows F o := by
  intro w fits hyps
  refine plain (by simp [h, Rule.scope]) ?_
  unfold judgeR12 at ok
  split at ok
  · rename_i x body hx hb
    split at ok
    · simp at ok
    rename_i a new hp
    split at ok
    · simp at ok
    rename_i goal hg
    simp only [Bool.and_eq_true, decide_eq_true_eq] at ok
    have zero := equality_zero hx hyps
    have := accepted_body before hb fits (inherited_or_image fits ok.2 zero hyps)
    have same := image_value fits (pivot_value hp zero) hg
    have := congrArg (eval w.val) ok.1
    simp only [eval_sub, eval_scaled, eval_number, zero, mul_zero, same] at this
    omega
  · simp at ok

theorem split_child {F : File} {done : Done} (before : DoneSound F done) {i : Nat} {o body : Obligation} {fact : Lin}
    (hb : done.body? i = some body) (ok : splitChild o body fact = true) {w : World} (fits : Fits F w)
    (hyps : ∀ f ∈ o.facts, 0 ≤ eval w.val f) (hfact : 0 ≤ eval w.val fact) : 0 ≤ eval w.val o.goal := by
  simp only [splitChild, Bool.and_eq_true, decide_eq_true_eq, List.all_eq_true, Bool.or_eq_true,
    List.contains_iff_mem] at ok
  simp only [Done.body?, Option.bind_eq_bind, Option.bind_eq_some_iff] at hb
  obtain ⟨c, hc, hb⟩ := hb
  split at hb
  · rename_i hs
    simp only [Option.some.injEq] at hb
    subst hb
    have := before.claims i c hc w fits (by
      intro f hf
      obtain ⟨h, hh, htag, rfl⟩ := mem_given.1 hf
      rcases ok.2 h hh with ((h1 | h1) | h1) | h1
      · exact absurd h1 htag.1
      · exact absurd h1 htag.2
      · rw [h1]; exact hfact
      · exact hyps _ h1)
    simp only [Option.isNone_iff_eq_none] at hs
    simp only [GoalHolds, hs] at this
    rw [← ok.1]; exact this
  · simp at hb

theorem r5_sound (F : File) (done : Done) (o : Obligation) (split : Lin) (a b : Nat)
    (before : DoneSound F done) (h : o.rule = .r5 split a b) (ok : judgeR5 done o split a b = true) :
    Follows F o := by
  intro w fits hyps
  refine plain (by simp [h, Rule.scope]) ?_
  unfold judgeR5 at ok
  split at ok
  · rename_i first second h1 h2
    simp only [Bool.and_eq_true] at ok
    by_cases hc : 0 ≤ eval w.val split
    · exact split_child before h1 ok.1 fits hyps hc
    · exact split_child before h2 ok.2 fits hyps (by rw [eval_negated]; omega)
  · simp at ok

theorem base_facts {F : File} {w : World} (fits : Fits F w) (names : List Name) (facts : List Lin)
    (h : baseFacts F names = some facts) : ∀ g ∈ facts, 0 ≤ eval w.val g := by
  induction names generalizing facts with
  | nil =>
    simp only [baseFacts, Option.some.injEq] at h
    subst h; simp
  | cons y ys ih =>
    simp only [baseFacts, Option.bind_eq_bind, Option.bind_eq_some_iff] at h
    obtain ⟨tail, ht, h⟩ := h
    split at h
    · rename_i f argument happ
      simp only [Option.bind_eq_some_iff, Option.some.injEq] at h
      obtain ⟨head, hh, rfl⟩ := h
      intro g hg
      rcases List.mem_append.1 hg with hg | hg
      · exact value_facts fits happ hh g hg
      · exact ih tail ht g hg
    · simp only [Option.some.injEq] at h
      subst h; exact ih tail ht

theorem r9_base_sound (F : File) (o : Obligation) (a : Name) (cert : List Nat)
    (h : o.rule = .r9base a cert) (ok : judgeR9base F o a cert = true) : Follows F o := by
  intro w fits hyps
  refine plain (by simp [h, Rule.scope]) ?_
  simp only [judgeR9base, Bool.and_eq_true] at ok
  obtain ⟨_, ok⟩ := ok
  split at ok
  · rename_i facts hf
    exact certified_sound w.val o cert facts [] ok hyps (base_facts fits _ _ hf) (by simp)
  · simp at ok

theorem equal_facts {F : File} {w : World} (fits : Fits F w) {o : Obligation} {a b : Name} {i j : Int}
    {facts : List Lin} (h : equalFacts F o a b i j = some facts) (hyps : ∀ f ∈ o.facts, 0 ≤ eval w.val f) :
    ∀ g ∈ facts, 0 ≤ eval w.val g := by
  simp only [equalFacts, Option.bind_eq_bind, Option.bind_eq_some_iff] at h
  obtain ⟨⟨f, p⟩, ha, ⟨g, q⟩, hb, x, hx, h⟩ := h
  dsimp only at h
  split at h
  · rename_i hc
    obtain ⟨rfl, rfl⟩ := hc
    have zero := equality_zero hx hyps
    rw [eval_sub] at zero
    have same : w.val a = w.val b := by
      rw [app_value fits ha, app_value fits hb, show eval w.val p = eval w.val q by omega]
    have two : ∀ e ∈ [sub (single a) (single b), sub (single b) (single a)], 0 ≤ eval w.val e := by
      simp [same]
    split at h
    · simp only [Option.bind_eq_some_iff, Option.some.injEq] at h
      obtain ⟨more, hm, rfl⟩ := h
      intro e he
      rcases List.mem_append.1 he with he | he
      · exact two e he
      · exact value_facts fits hb hm e he
    · simp only [Option.some.injEq] at h
      subst h; exact two
  · simp at h

theorem r9_equal_sound (F : File) (o : Obligation) (a b : Name) (i j : Int) (cert : List Nat)
    (h : o.rule = .r9equal a b i j cert) (ok : judgeR9equal F o a b i j cert = true) : Follows F o := by
  intro w fits hyps
  refine plain (by simp [h, Rule.scope]) ?_
  unfold judgeR9equal at ok
  split at ok
  · rename_i facts hf
    exact certified_sound w.val o cert facts [] ok hyps (equal_facts fits hf hyps) (by simp)
  · simp at ok

theorem step_facts {F : File} {w : World} (fits : Fits F w) {o : Obligation} {a b c : Name}
    {facts : List Lin} (h : stepFacts F o a b c = some facts) (hyps : ∀ f ∈ o.facts, 0 ≤ eval w.val f) :
    ∀ g ∈ facts, 0 ≤ eval w.val g := by
  simp only [stepFacts, Option.bind_eq_bind, Option.bind_eq_some_iff] at h
  obtain ⟨⟨f, p⟩, ha, ⟨g, q⟩, hb, ⟨k, l⟩, hc, s, hs, h⟩ := h
  dsimp only at h hs
  split at h
  · rename_i hall
    obtain ⟨rfl, rfl, rfl, rfl, hl⟩ := hall
    obtain ⟨hm, rfl⟩ := spec_some hs
    simp only [Option.some.injEq] at h
    subst h
    have low := hyps l hl
    have := (fits.specs s hm).step (eval w.val l + 2) (by omega)
    rw [show eval w.val l + 2 - 1 = eval w.val l + 1 by ring, show eval w.val l + 2 - 2 = eval w.val l by ring] at this
    have zero : w.val a - s.c1 * w.val b - s.c2 * w.val c - s.c0 = 0 := by
      rw [app_value fits ha, app_value fits hb, app_value fits hc]
      simp only [eval_add, eval_number]
      rw [this]; ring
    simp [zero]
  · simp at h

theorem r9_step_sound (F : File) (o : Obligation) (a b c : Name) (cert : List Nat)
    (h : o.rule = .r9step a b c cert) (ok : judgeR9step F o a b c cert = true) : Follows F o := by
  intro w fits hyps
  refine plain (by simp [h, Rule.scope]) ?_
  unfold judgeR9step at ok
  split at ok
  · rename_i facts hf
    exact certified_sound w.val o cert facts [] ok hyps (step_facts fits hf hyps) (by simp)
  · simp at ok

theorem r13_sound (F : File) (o : Obligation) (k : Int) (root : Lin)
    (h : o.rule = .r13 k root) (ok : judgeR13 F o k root = true) : Follows F o := by
  intro w fits _
  refine plain (by simp [h, Rule.scope]) ?_
  simp only [judgeR13, Bool.and_eq_true, decide_eq_true_eq] at ok
  obtain ⟨hk, ok⟩ := ok
  split at ok
  · rename_i square hs
    simp only [decide_eq_true_eq] at ok
    have := congrArg (eval w.val) ok
    rw [eval_sub, product_eval fits hs, eval_number] at this
    have := mul_self_nonneg (eval w.val root)
    omega
  · simp at ok

theorem r16_sound (F : File) (o : Obligation) (i j : Int) (cert : List Nat)
    (h : o.rule = .r16 i j cert) (ok : judgeR16 F o i j cert = true) : Follows F o := by
  intro w fits hyps
  refine plain (by simp [h, Rule.scope]) ?_
  unfold judgeR16 at ok
  split at ok
  · rename_i r hr
    refine certified_sound w.val o cert [] [r] ok hyps (by simp) ?_
    simp only [productOfHyps, Option.bind_eq_bind, Option.bind_eq_some_iff] at hr
    obtain ⟨p, hp, q, hq, hr⟩ := hr
    split at hr
    · simp only [List.mem_singleton, forall_eq]
      rw [product_eval fits hr]
      exact mul_nonneg (hyps p (hypAt_mem hp)) (hyps q (hypAt_mem hq))
    · simp at hr
  · simp at ok

theorem judge_sound {F : File} (declared : declaredTogether F = true) {done : Done} (before : DoneSound F done)
    {o : Obligation} (ok : judge F done o = true) : Follows F o := by
  unfold judge at ok
  split at ok
  · rename_i h; exact r1_sound F o _ h ok
  · rename_i h; exact r2_sound F done o _ _ _ _ before h ok
  · rename_i h; exact r12_sound F done o _ _ _ _ before h ok
  · rename_i h; exact r3_sound F done o _ _ _ declared before h ok
  · rename_i h; exact r3_pair_sound F done o _ _ _ _ _ _ declared before h ok
  · rename_i h; exact r4_sound F done o _ _ _ declared before h ok
  · rename_i h; exact r5_sound F done o _ _ _ before h ok
  · rename_i h; exact r9_base_sound F o _ _ h ok
  · rename_i h; exact r9_equal_sound F o _ _ _ _ _ h ok
  · rename_i h; exact r9_step_sound F o _ _ _ _ h ok
  · rename_i h; exact r11_sound F done o _ _ _ declared before h ok
  · rename_i h; exact r13_sound F o _ _ h ok
  · rename_i h; exact r14_sound F o _ _ _ _ h ok
  · rename_i h; exact r15_sound F o _ _ h ok
  · rename_i h; exact r16_sound F o _ _ _ h ok
  · rename_i h; exact r17_min_sound F o _ _ _ h ok
  · rename_i h; exact r17_nonneg_sound F o _ h ok
  · rename_i h; exact r17_power_sound F o _ _ _ h ok

theorem read_judged {F : File} {done : Done} {o : Obligation} (ok : judge F done o = true)
    (h : o.rule.isRead = true) : ReadJudged F o := by
  unfold judge at ok
  unfold ReadJudged
  cases hr : o.rule <;> simp_all [Rule.isRead]

theorem claim_of {F : File} (declared : declaredTogether F = true) {done : Done} (before : DoneSound F done)
    {o : Obligation} (h1 : judge F done o = true) (h2 : cellsSupported F done o = true)
    (h3 : lawsSupported done o = true) : Claim F o :=
  fun w fits others => judge_sound declared before h1 w fits
    (cells_sound F done o w declared before h2 fits (laws_sound F done o w before h3 fits others))

theorem next_sound {F : File} {done : Done} (before : DoneSound F done) {o : Obligation} {good : Bool}
    (h : good = true → Claim F o ∧ (o.rule.isRead = true → ReadJudged F o)) : DoneSound F (done.next o good) := by
  constructor
  · intro i p hp
    unfold Done.accepted? at hp
    split at hp
    · simp at hp
    rename_i hi
    split at hp
    · rename_i q hq
      simp only [Option.some.injEq] at hp
      subst hp
      simp only [Done.next, Array.getElem?_push] at hq
      split at hq
      · simp only [Option.some.injEq, Prod.mk.injEq] at hq
        obtain ⟨rfl, rfl⟩ := hq
        exact (h rfl).1
      · refine before.claims i q ?_
        simp only [Done.accepted?, ite_eq_right hi, hq]
    · simp at hp
  · intro p hp
    simp only [Done.next] at hp
    split at hp
    · rename_i hg
      simp only [Bool.and_eq_true] at hg
      rcases List.mem_cons.1 hp with rfl | hp
      · exact (h hg.1).2 hg.2
      · exact before.reads p hp
    · exact before.reads p hp

theorem run_keeps {F : File} (rest : List Obligation) (done last : Done) (h : runFrom F rest done = .ok last) :
    ∀ p ∈ done.all, p ∈ last.all := by
  induction rest generalizing done with
  | nil =>
    simp only [runFrom, Except.ok.injEq] at h
    subst h; exact fun p hp => hp
  | cons o rest ih =>
    simp only [runFrom] at h
    split at h
    · simp at h
    · intro p hp
      exact ih _ h p (by simp [Done.next, hp])

theorem run_sound {F : File} (declared : declaredTogether F = true) (rest : List Obligation) (done last : Done)
    (before : DoneSound F done) (h : runFrom F rest done = .ok last) (all : ∀ p ∈ last.all, p.2 = true) :
    ∀ o ∈ rest, Claim F o := by
  induction rest generalizing done with
  | nil => simp
  | cons o rest ih =>
    simp only [runFrom] at h
    split at h
    · simp at h
    have good := all (o, judge F done o && cellsSupported F done o && lawsSupported done o) (run_keeps rest _ last h _ (by simp [Done.next]))
    simp only [Bool.and_eq_true] at good
    have claim := claim_of declared before good.1.1 good.1.2 good.2
    intro p hp
    rcases List.mem_cons.1 hp with rfl | hp
    · exact claim
    · exact ih _ (next_sound before fun _ => ⟨claim, read_judged good.1.1⟩) h p hp

theorem claim_valid {F : File} {o : Obligation} (h : Claim F o) : Valid F o := by
  intro w fits hyps hscope
  have := h w fits hyps
  unfold GoalHolds at this
  split at this
  · exact this
  · rename_i x bound hs
    obtain ⟨h1, h2⟩ := hscope x bound hs
    exact this _ w h1 h2 (alters_self F w fits x)

theorem file_sound (F G : File) (h : judged F = .accepted G) :
    G = F ∧ Meaningful F ∧ ∀ o ∈ F.obligations, Valid F o := by
  unfold judged at h
  split at h
  · rename_i declared
    split at h
    · simp at h
    rename_i done hrun
    split at h
    · rename_i all
      split at h
      swap
      · simp at h
      simp only [Outcome.accepted.injEq] at h
      refine ⟨h.symm, world_exists F declared, fun o ho => claim_valid ?_⟩
      refine run_sound declared F.obligations _ done ⟨?_, by simp⟩ hrun ?_ o ho
      · intro i o hi
        unfold Done.accepted? at hi
        split at hi <;> simp at hi
      · intro p hp
        simp only [Array.all_eq_true_iff_forall_mem] at all
        exact all p hp
    · simp at h
  · simp at h

theorem counted (F G : File) (h : judged F = .accepted G) :
    (∀ B ∈ F.blocks, Costs F B) ∧ ∀ B ∈ F.lowers, CostsAtLeast F B := by
  have valid := (file_sound F G h).2.2
  unfold judged at h
  split at h
  · split at h
    · simp at h
    split at h
    · split at h
      · rename_i hcount
        exact blocks_sound valid hcount
      · simp at h
    · simp at h
  · simp at h

theorem cost_sound (F G : File) (h : judged F = .accepted G) : ∀ B ∈ F.blocks, Costs F B := (counted F G h).1

theorem cost_min_sound (F G : File) (h : judged F = .accepted G) : ∀ B ∈ F.lowers, CostsAtLeast F B :=
  (counted F G h).2

theorem text_judged {data : ByteArray} {F : File} (h : check data = .accepted F) : judged F = .accepted F := by
  unfold check at h
  split at h
  · simp at h
  · obtain rfl := (file_sound _ _ h).1
    exact h

theorem text_cost_sound (data : ByteArray) (F : File) (h : check data = .accepted F) : ∀ B ∈ F.blocks, Costs F B :=
  cost_sound F F (text_judged h)

theorem text_cost_min_sound (data : ByteArray) (F : File) (h : check data = .accepted F) :
    ∀ B ∈ F.lowers, CostsAtLeast F B := cost_min_sound F F (text_judged h)

theorem text_sound (data : ByteArray) (F : File) (h : check data = .accepted F) :
    (∃ r, readFile data = .ok r ∧ r.file = F) ∧ Meaningful F ∧ ∀ o ∈ F.obligations, Valid F o := by
  unfold check at h
  split at h
  · simp at h
  · rename_i r hr
    obtain ⟨rfl, h1, h2⟩ := file_sound _ _ h
    exact ⟨⟨r, hr, rfl⟩, h1, h2⟩

end RulSem.CrossChecker.Proof
