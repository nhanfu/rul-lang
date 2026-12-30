import RulSem.CrossCheckerWorld

namespace RulSem.CrossChecker.Proof

theorem named_some {F : File} {p : Meaning → Bool} {x : Name} (h : F.named? p = some x) :
    ∃ d ∈ F.decls, d.name = x ∧ p d.meaning = true := by
  simp only [File.named?, Option.map_eq_some_iff] at h
  obtain ⟨d, h1, h2⟩ := h
  exact ⟨d, List.mem_of_find?_eq_some h1, h2, by simpa using List.find?_some h1⟩

theorem app_some {F : File} {x f : Name} {argument : Lin} (h : F.app? x = some (f, argument)) :
    F.meaning? x = some (.app f argument) := by
  unfold File.app? at h
  split at h <;> simp_all

theorem meaning_value {F : File} {w : World} (fits : Fits F w) {x : Name} {m : Meaning}
    (h : F.meaning? x = some m) : w.val x = m.value w := by
  obtain ⟨d, hd, rfl, rfl⟩ := meaning_some h
  exact fits.decls d hd

theorem app_value {F : File} {w : World} (fits : Fits F w) {x f : Name} {argument : Lin}
    (h : F.app? x = some (f, argument)) : w.val x = w.fn f (eval w.val argument) :=
  meaning_value fits (app_some h)

theorem product_value {F : File} {w : World} (fits : Fits F w) {x y m : Name}
    (h : F.product? x y = some m) : w.val m = w.val x * w.val y := by
  obtain ⟨d, hd, rfl, hp⟩ := named_some h
  simp only [decide_eq_true_eq] at hp
  rw [fits.decls d hd]
  rcases hp with hp | hp <;> rw [hp] <;> simp only [Meaning.value]
  ring

theorem spec_some {F : File} {f : Name} {s : Spec} (h : F.spec? f = some s) : s ∈ F.specs ∧ s.name = f :=
  ⟨List.mem_of_find?_eq_some h, by simpa using List.find?_some h⟩

theorem timesTerm_value {F : File} {w : World} (fits : Fits F w) (x : Name) (a rest : Int)
    (ts : List (Name × Int)) (g : Lin) (h : timesTerm F x a rest ts = some g) :
    eval w.val g = a * w.val x * (weigh w.val ts + rest) := by
  induction ts generalizing g with
  | nil =>
    simp only [timesTerm, Option.some.injEq] at h
    subst h
    simp only [eval_scaled, eval_single, weigh_nil]; ring
  | cons t ts ih =>
    obtain ⟨y, b⟩ := t
    simp only [timesTerm, Option.bind_eq_bind, Option.bind_eq_some_iff, Option.pure_def, Option.some.injEq] at h
    obtain ⟨m, hm, tail, ht, rfl⟩ := h
    simp only [eval_add, eval_scaled, eval_single, ih tail ht, product_value fits hm, weigh_cons]; ring

theorem times_value {F : File} {w : World} (fits : Fits F w) (g : Lin) (rest : Int)
    (ts : List (Name × Int)) (r : Lin) (h : times F g rest ts = some r) :
    eval w.val r = (weigh w.val ts + rest) * eval w.val g := by
  induction ts generalizing r with
  | nil =>
    simp only [times, Option.some.injEq] at h
    subst h
    simp only [eval_scaled, weigh_nil]; ring
  | cons t ts ih =>
    obtain ⟨x, a⟩ := t
    simp only [times, Option.bind_eq_bind, Option.bind_eq_some_iff, Option.pure_def, Option.some.injEq] at h
    obtain ⟨head, hh, tail, ht, rfl⟩ := h
    simp only [eval_add, timesTerm_value fits _ _ _ _ _ hh, ih tail ht, weigh_cons, eval_eq w.val g]; ring

theorem product_eval {F : File} {w : World} (fits : Fits F w) {f g r : Lin} {scale : Int}
    (h : product F f g scale = some r) : eval w.val r = eval w.val f * eval w.val g := by
  unfold product at h
  split at h
  · rw [times_value fits g _ _ r h, eval_eq w.val f]
  · simp at h

theorem hypAt_mem {o : Obligation} {i : Int} {f : Lin} (h : hypAt o i = some f) : f ∈ o.facts := by
  unfold hypAt at h
  split at h
  · exact List.mem_of_getElem? h
  · simp at h

theorem equality_zero {ρ : Name → Int} {o : Obligation} {i j : Int} {x : Lin} (h : equality o i j = some x)
    (hyps : ∀ f ∈ o.facts, 0 ≤ eval ρ f) : eval ρ x = 0 := by
  simp only [equality, Option.bind_eq_bind, Option.bind_eq_some_iff] at h
  obtain ⟨a, ha, b, hb, h⟩ := h
  split at h
  · rename_i hz
    simp only [Option.some.injEq] at h
    subst h
    have h1 := hyps a (hypAt_mem ha)
    have h2 := hyps b (hypAt_mem hb)
    have h3 := congrArg (eval ρ) hz
    simp only [eval_add, eval_number] at h3
    omega
  · simp at h

theorem pivot_value {ρ : Name → Int} {x new : Lin} {a : Name} (h : pivot x = some (a, new)) (hx : eval ρ x = 0) :
    eval ρ new = ρ a := by
  simp only [pivot, Option.map_eq_some_iff] at h
  obtain ⟨t, _, h⟩ := h
  simp only [Prod.mk.injEq] at h
  obtain ⟨rfl, rfl⟩ := h
  simp only [eval_sub, eval_single, hx]; ring

theorem mapped_value {ρ σ : Name → Int} (term : Name → Int → Option Lin) (rest : Int) (ts : List (Name × Int))
    (hterm : ∀ y ∈ ts.map (·.1), ∀ c g, term y c = some g → eval ρ g = c * σ y) (r : Lin)
    (h : mapped term rest ts = some r) : eval ρ r = weigh σ ts + rest := by
  induction ts generalizing r with
  | nil =>
    simp only [mapped, Option.some.injEq] at h
    subst h; simp
  | cons t ts ih =>
    obtain ⟨y, c⟩ := t
    simp only [mapped, Option.bind_eq_bind, Option.bind_eq_some_iff, Option.pure_def, Option.some.injEq] at h
    obtain ⟨head, hh, tail, ht, rfl⟩ := h
    simp only [List.map_cons, List.mem_cons, forall_eq_or_imp] at hterm
    simp only [eval_add, hterm.1 c head hh, ih hterm.2 tail ht, weigh_cons]; ring

theorem image_value {F : File} {w : World} (fits : Fits F w) {x : Name} {new f r : Lin}
    (hn : eval w.val new = w.val x) (h : image F x new f = some r) : eval w.val r = eval w.val f := by
  rw [eval_eq w.val f]
  refine mapped_value (imageTerm F x new) f.const f.terms ?_ r h
  intro y _ c g hg
  unfold imageTerm at hg
  split at hg
  · rename_i hy
    simp only [Option.some.injEq] at hg
    subst hg; simp [hn, hy]
  · split at hg
    · rename_i a b hm
      split at hg
      · simp only [Option.map_eq_some_iff] at hg
        obtain ⟨p, hp, rfl⟩ := hg
        rw [eval_scaled, product_eval fits hp, meaning_value fits hm]
        have side : ∀ z, eval w.val (if z = x then new else single z) = w.val z := by
          intro z; split
          · rename_i hz; rw [hn, hz]
          · simp
        rw [side, side]; rfl
      · simp only [Option.some.injEq] at hg
        subst hg; simp
    · simp only [Option.some.injEq] at hg
      subst hg; simp

theorem mem_given {o : Obligation} {f : Lin} : f ∈ o.given ↔ ∃ h ∈ o.hyps, (h.1 ≠ .cell ∧ h.1 ≠ .law) ∧ h.2 = f := by
  simp only [Obligation.given, List.mem_map, List.mem_filter, decide_eq_true_eq]
  exact ⟨fun ⟨h, ⟨h1, h2⟩, h3⟩ => ⟨h, h1, h2, h3⟩, fun ⟨h, h1, h2, h3⟩ => ⟨h, ⟨h1, h2⟩, h3⟩⟩

theorem given_needed {o : Obligation} {f : Lin} (h : f ∈ o.given) : f ∈ o.needed := by
  obtain ⟨p, h1, h2, h3⟩ := mem_given.1 h
  simp only [Obligation.needed, List.mem_map, List.mem_filter, decide_eq_true_eq]
  exact ⟨p, ⟨h1, h2.2⟩, h3⟩

theorem accepted_body {F : File} {done : Done} (before : DoneSound F done) {i : Nat} {body : Obligation}
    (h : done.body? i = some body) {w : World} (fits : Fits F w) (hyps : ∀ f ∈ body.needed, 0 ≤ eval w.val f) :
    0 ≤ eval w.val body.goal := by
  simp only [Done.body?, Option.bind_eq_bind, Option.bind_eq_some_iff] at h
  obtain ⟨b, hb, h⟩ := h
  split at h
  · rename_i hs
    simp only [Option.some.injEq] at h
    subst h
    have := before.claims i b hb w fits fun f hf => hyps f (given_needed hf)
    simp only [Option.isNone_iff_eq_none] at hs
    simpa only [GoalHolds, hs] using this
  · simp at h

theorem inherited_facts {o body : Obligation} (h : inherited o body = true) : ∀ f ∈ body.needed, f ∈ o.facts := by
  simpa [inherited] using h

theorem exactly_facts {body : Obligation} {allowed : List Lin} (h : exactly body allowed = true) :
    ∀ f ∈ body.needed, f ∈ allowed := by
  simp only [exactly, Bool.and_eq_true, List.all_eq_true, List.contains_iff_mem] at h
  exact h.1

theorem inherited_or_image {F : File} {w : World} (fits : Fits F w) {o body : Obligation} {x : Lin}
    (h : inheritedOrImage F o body x = true) (hx : eval w.val x = 0)
    (hyps : ∀ f ∈ o.facts, 0 ≤ eval w.val f) : ∀ f ∈ body.needed, 0 ≤ eval w.val f := by
  intro f hf
  by_cases hm : f ∈ o.facts
  · exact hyps f hm
  have hmissing : f ∈ body.needed.filter fun h => !o.facts.contains h := by
    simp [List.mem_filter, hf, hm]
  simp only [inheritedOrImage, Bool.or_eq_true, List.isEmpty_iff] at h
  rcases h with h | h
  · rw [h] at hmissing; simp at hmissing
  · split at h
    · simp at h
    · rename_i a new hp
      simp only [List.all_eq_true] at h
      have := h f hmissing
      simp only [List.contains_iff_mem, List.mem_map] at this
      obtain ⟨g, hg, he⟩ := this
      rw [image_value fits (pivot_value hp hx) he]
      exact hyps g hg

theorem substituted_value {F : File} (declared : declaredTogether F = true) {w w' : World} (fits : Fits F w)
    {x : Name} {new f r : Lin} (ha : Alters F w w' x (eval w.val new)) {depends : Node → Bool}
    (hc : closed F x depends = true) (hf : onlyThroughApps F x depends f = true)
    (h : substituted F x new f = some r) : eval w.val r = eval w'.val f := by
  rw [eval_eq w'.val f]
  refine mapped_value (substTerm F x new) f.const f.terms ?_ r h
  intro y hy c g hg
  simp only [onlyThroughApps, List.all_eq_true] at hf
  have hy' := hf y hy
  unfold substTerm at hg
  split at hg
  · rename_i hyx
    simp only [Option.some.injEq] at hg
    subst hg; rw [eval_scaled, hyx, ha.new]
  · rename_i hyx
    split at hg
    · rename_i fn argument happ
      rw [happ] at hy'
      simp only [List.all_eq_true, Bool.or_eq_true, decide_eq_true_eq, Bool.not_eq_true'] at hy'
      have hwithout : eval w'.val (without argument x) = eval w.val (without argument x) := by
        apply eval_congr
        intro z hz
        obtain ⟨hz1, hz2⟩ := names_without hz
        have := (hy' z hz1).resolve_left hz2
        exact (alter_same declared fits ha hc _ this).names z rfl
      have hnew : eval w'.val argument = eval w.val (replaced argument x new) := by
        rw [eval_split w'.val argument x, eval_replaced, hwithout, ha.new]
      have hvalue : w'.val y = w.fn fn (eval w.val (replaced argument x new)) := by
        rw [app_value ha.fits happ, ha.fn, hnew]
      split at hg
      · rename_i hz
        simp only [Option.some.injEq] at hg
        subst hg
        rw [eval_scaled, eval_single, hvalue, app_value fits happ, eval_replaced, eval_split w.val argument x, hz]
        simp
      · split at hg
        · simp at hg
        · simp only [Option.map_eq_some_iff] at hg
          obtain ⟨z, hz, rfl⟩ := hg
          obtain ⟨d, hd, rfl, hm⟩ := named_some hz
          simp only [decide_eq_true_eq] at hm
          rw [eval_scaled, eval_single, hvalue, fits.decls d hd, hm]; rfl
    · rename_i happ
      rw [happ] at hy'
      simp only [Bool.or_eq_true, decide_eq_true_eq, Bool.not_eq_true'] at hy'
      simp only [Option.some.injEq] at hg
      subst hg
      rw [eval_scaled, eval_single, (alter_same declared fits ha hc _ (hy'.resolve_left hyx)).names y rfl]

theorem pair_value (s : Spec) (f : Int → Int) (hf : s.Holds f) (n : Nat) (p : Int × Int) (h : s.pair n = some p) :
    f n = p.1 ∧ f (n + 1) = p.2 := by
  induction n generalizing p with
  | zero =>
    simp only [Spec.pair, Option.some.injEq] at h
    subst h
    exact ⟨hf.zero, by simpa using hf.one⟩
  | succ n ih =>
    simp only [Spec.pair, Option.bind_eq_bind, Option.bind_eq_some_iff] at h
    obtain ⟨q, hq, h⟩ := h
    obtain ⟨h1, h2⟩ := ih q hq
    split at h
    · simp only [Option.some.injEq] at h
      subst h
      refine ⟨by push_cast; exact h2, ?_⟩
      rw [hf.step _ (by push_cast; omega)]
      have e1 : ((n + 1 : Nat) : Int) + 1 - 1 = n + 1 := by push_cast; ring
      have e2 : ((n + 1 : Nat) : Int) + 1 - 2 = n := by push_cast; ring
      rw [e1, e2, h1, h2]
    · simp at h

theorem spec_value (s : Spec) (f : Int → Int) (hf : s.Holds f) (c v : Int) (h : s.value c = some v) : f c = v := by
  unfold Spec.value at h
  split at h
  · simp at h
  · rename_i hc
    have hc : 0 ≤ c := by omega
    split at h
    · rename_i hn
      simp only [Option.some.injEq] at h
      have : c = 0 := by omega
      rw [this, hf.zero, h]
    · rename_i n hn
      simp only [Option.map_eq_some_iff] at h
      obtain ⟨p, hp, rfl⟩ := h
      have : c = n + 1 := by omega
      rw [this]
      exact (pair_value s f hf n p hp).2

theorem eval_constant (ρ : Name → Int) {f : Lin} (h : f.terms = []) : eval ρ f = f.const := by
  rw [eval_eq, h]; simp

theorem value_facts {F : File} {w : World} (fits : Fits F w) {y f : Name} {argument : Lin} {facts : List Lin}
    (happ : F.app? y = some (f, argument)) (h : valueFacts F y f argument = some facts) :
    ∀ g ∈ facts, 0 ≤ eval w.val g := by
  simp only [valueFacts, Option.bind_eq_bind, Option.bind_eq_some_iff] at h
  obtain ⟨s, hs, h⟩ := h
  split at h
  · rename_i hc
    simp only [Option.bind_eq_some_iff, Option.some.injEq] at h
    obtain ⟨v, hv, rfl⟩ := h
    obtain ⟨hm, rfl⟩ := spec_some hs
    have : w.val y = v := by
      rw [app_value fits happ, eval_constant _ hc]
      exact spec_value s _ (fits.specs s hm) _ v hv
    simp [this]
  · simp at h

end RulSem.CrossChecker.Proof
