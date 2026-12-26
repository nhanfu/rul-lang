import RulSem.CrossCheckerLin

namespace RulSem.CrossChecker.Proof

theorem meaning_some {F : File} {x : Name} {m : Meaning} (h : F.meaning? x = some m) :
    ∃ d ∈ F.decls, d.name = x ∧ d.meaning = m := by
  simp only [File.meaning?, Option.map_eq_some_iff] at h
  obtain ⟨d, h1, h2⟩ := h
  exact ⟨d, List.mem_of_find?_eq_some h1, by simpa using List.find?_some h1, h2⟩

theorem meaning_none {F : File} {x : Name} : F.meaning? x = none ↔ Undeclared F x := by
  simp [File.meaning?, Undeclared]

theorem maker_some {F : File} {region : Name} {version : Nat} {s : Store}
    (h : F.maker? region version = some s) : s ∈ F.stores ∧ s.region = region ∧ s.before + 1 = version := by
  cases version with
  | zero => simp [File.maker?] at h
  | succ before =>
    simp only [File.maker?, File.store?] at h
    have := List.find?_some h
    simp only [decide_eq_true_eq] at this
    exact ⟨List.mem_of_find?_eq_some h, this.1, by omega⟩

theorem maker_none {F : File} {region : Name} {version : Nat} (h : F.maker? region version = none) :
    Unmade F region version := by
  intro s hs hc
  cases version with
  | zero => omega
  | succ before =>
    simp only [File.maker?, File.store?, List.find?_eq_none, decide_eq_true_eq] at h
    exact h s hs ⟨hc.1, by omega⟩

theorem unmade {F : File} {region : Name} {version : Nat} (h : Unmade F region version) :
    F.maker? region version = none := by
  cases hm : F.maker? region version with
  | none => rfl
  | some s => exact absurd (maker_some hm).2 (h s (maker_some hm).1)

theorem find_nodup {α β : Type} [DecidableEq β] (key : α → β) (l : List α) (h : (l.map key).Nodup)
    (a : α) (ha : a ∈ l) (p : α → Bool) (hp : ∀ b, p b = true ↔ key b = key a) : l.find? p = some a := by
  induction l with
  | nil => simp at ha
  | cons b l ih =>
    simp only [List.map_cons, List.nodup_cons, List.mem_map, not_exists, not_and] at h
    rcases List.mem_cons.1 ha with rfl | ha
    · rw [List.find?_cons_of_pos ((hp a).2 rfl)]
    · rw [List.find?_cons_of_neg (fun hb => h.1 a ha ((hp b).1 hb).symm)]
      exact ih h.2 ha

structure Same (w w' : World) (n : Node) : Prop where
  names : ∀ x, n = .name x → w'.val x = w.val x
  states : ∀ region version, n = .state region version → w'.mem region version = w.mem region version

theorem names_same {w w' : World} (f : Lin) (h : ∀ n ∈ f.names.map Node.name, Same w w' n) :
    eval w'.val f = eval w.val f :=
  eval_congr f fun y hy => (h (.name y) (List.mem_map_of_mem hy)).names y rfl

theorem meaning_same {w w' : World} (hf : w'.fn = w.fn) (hl : w'.log = w.log) (m : Meaning) (h : ∀ n ∈ m.uses, Same w w' n) :
    m.value w' = m.value w := by
  cases m with
  | app f argument => simp only [Meaning.value, hf, names_same argument h]
  | mono a b =>
    simp only [Meaning.uses, List.mem_cons, List.not_mem_nil, or_false, forall_eq_or_imp, forall_eq] at h
    simp only [Meaning.value, h.1.names a rfl, h.2.names b rfl]
  | cell region version index =>
    simp only [Meaning.uses, List.mem_cons, forall_eq_or_imp] at h
    simp only [Meaning.value, names_same index h.2, h.1.states region version rfl]
  | rapp region version count =>
    simp only [Meaning.uses, List.mem_cons, List.not_mem_nil, or_false, forall_eq] at h
    simp only [Meaning.value, h.states region version rfl]
  | ilog2 argument => simp only [Meaning.value, hl, names_same argument h]
  | min a b =>
    simp only [Meaning.uses, List.map_append, List.mem_append] at h
    simp only [Meaning.value, names_same a fun n hn => h n (.inl hn), names_same b fun n hn => h n (.inr hn)]

def stored (w : World) (s : Store) (i : Int) : Int :=
  if i = eval w.val s.index then eval w.val s.value else w.mem s.region s.before i

theorem stored_same {w w' : World} (s : Store) (h : ∀ n ∈ s.uses, Same w w' n) : stored w' s = stored w s := by
  simp only [Store.uses, List.mem_cons, forall_eq_or_imp, List.map_append, List.mem_append] at h
  funext i
  simp only [stored, names_same s.index fun n hn => h.2 n (.inl hn), names_same s.value fun n hn => h.2 n (.inr hn),
    h.1.states s.region s.before rfl]

def pass (F : File) (base w : World) : World where
  val x := match F.meaning? x with
    | some m => m.value w
    | none => base.val x
  fn := base.fn
  mem region version := match F.maker? region version with
    | some s => stored w s
    | none => base.mem region version
  log := base.log

def passes (F : File) (base : World) : Nat → World
  | 0 => base
  | n + 1 => pass F base (passes F base n)

theorem passes_fn (F : File) (base : World) (n : Nat) : (passes F base n).fn = base.fn := by
  cases n <;> rfl

theorem passes_log (F : File) (base : World) (n : Nat) : (passes F base n).log = base.log := by
  cases n <;> rfl

theorem ordered_name {F : File} {rank : Node → Nat} (h : ordered F rank = true) {d : Decl} (hd : d ∈ F.decls)
    {n : Node} (hn : n ∈ d.meaning.uses) : rank n < rank (.name d.name) := by
  simp only [ordered, Bool.and_eq_true, List.all_eq_true, decide_eq_true_eq] at h
  exact h.1 d hd n hn

theorem ordered_state {F : File} {rank : Node → Nat} (h : ordered F rank = true) {s : Store} (hs : s ∈ F.stores)
    {n : Node} (hn : n ∈ s.uses) : rank n < rank (.state s.region (s.before + 1)) := by
  simp only [ordered, Bool.and_eq_true, List.all_eq_true, decide_eq_true_eq] at h
  exact h.2 s hs n hn

theorem passes_stable {F : File} {rank : Node → Nat} (h : ordered F rank = true) (base : World) (n : Nat) :
    ∀ node, rank node < n → Same (passes F base n) (passes F base (n + 1)) node := by
  induction n with
  | zero => intro node hn; omega
  | succ n ih =>
    intro node hn
    constructor
    · rintro x rfl
      show (pass F base (passes F base (n + 1))).val x = (pass F base (passes F base n)).val x
      simp only [pass]
      cases hm : F.meaning? x with
      | none => rfl
      | some m =>
        obtain ⟨d, hd, rfl, rfl⟩ := meaning_some hm
        apply meaning_same (by rw [passes_fn, passes_fn]) (by rw [passes_log, passes_log])
        intro u hu
        have := ordered_name h hd hu
        exact ih u (by omega)
    · rintro region version rfl
      show (pass F base (passes F base (n + 1))).mem region version = (pass F base (passes F base n)).mem region version
      simp only [pass]
      cases hm : F.maker? region version with
      | none => rfl
      | some s =>
        obtain ⟨hs, rfl, rfl⟩ := maker_some hm
        apply stored_same
        intro u hu
        have := ordered_state h hs hu
        exact ih u (by omega)

theorem bounded (rank : Node → Nat) (l : List Node) : ∃ top, ∀ n ∈ l, rank n < top := by
  induction l with
  | nil => exact ⟨0, by simp⟩
  | cons n l ih =>
    obtain ⟨top, h⟩ := ih
    refine ⟨top + rank n + 1, ?_⟩
    intro m hm
    rcases List.mem_cons.1 hm with rfl | hm
    · omega
    · have := h m hm; omega

theorem declared_parts {F : File} (h : declaredTogether F = true) :
    (F.decls.map (·.name)).Nodup ∧ (F.specs.map (·.name)).Nodup ∧
      (F.stores.map fun s => (s.region, s.before)).Nodup ∧ ∃ rank, ordered F rank = true := by
  simp only [declaredTogether, Bool.and_eq_true, decide_eq_true_eq] at h
  exact ⟨h.1.1.1, h.1.1.2, h.1.2, _, h.2⟩

theorem settle (F : File) (h : declaredTogether F = true) (base : World)
    (specs : ∀ s ∈ F.specs, s.Holds (base.fn s.name)) (logs : ∀ n, 1 ≤ n → base.log n = RulSem.Math.ilog2 n) :
    ∃ w, Fits F w ∧ (w.fn = base.fn ∧ w.log = base.log) ∧ (∀ x, Undeclared F x → w.val x = base.val x) ∧
      ∀ region version, Unmade F region version → w.mem region version = base.mem region version := by
  obtain ⟨h1, _, h3, rank, h4⟩ := declared_parts h
  obtain ⟨top, ht⟩ := bounded rank F.nodes
  refine ⟨passes F base (top + 1), ⟨?_, ?_, ?_, ?_⟩, ⟨passes_fn _ _ _, passes_log _ _ _⟩, ?_, ?_⟩
  · intro d hd
    have hm : F.meaning? d.name = some d.meaning := by
      have : F.decls.find? (fun e => e.name = d.name) = some d :=
        find_nodup (·.name) F.decls h1 d hd _ (by simp)
      rw [File.meaning?, this, Option.map_some]
    have hn := ht (.name d.name) (by simp only [File.nodes, List.mem_append, List.mem_map]; exact .inl ⟨d, hd, rfl⟩)
    rw [← (passes_stable h4 base (top + 1) (.name d.name) (by omega)).names d.name rfl]
    show (pass F base (passes F base (top + 1))).val d.name = _
    simp only [pass, hm]
  · intro s hs i
    have hm : F.maker? s.region (s.before + 1) = some s := by
      simp only [File.maker?, File.store?]
      exact find_nodup (fun s => (s.region, s.before)) F.stores h3 s hs _ (by simp)
    have hn := ht (.state s.region (s.before + 1))
      (by simp only [File.nodes, List.mem_append, List.mem_map]; exact .inr ⟨s, hs, rfl⟩)
    rw [← (passes_stable h4 base (top + 1) (.state s.region (s.before + 1)) (by omega)).states _ _ rfl]
    show (pass F base (passes F base (top + 1))).mem s.region (s.before + 1) i = _
    simp only [pass, hm]
    rfl
  · intro s hs
    rw [passes_fn]
    exact specs s hs
  · rw [passes_log]
    exact logs
  · intro x hx
    show (pass F base (passes F base top)).val x = _
    simp only [pass, meaning_none.2 hx]
  · intro region version hx
    show (pass F base (passes F base top)).mem region version = _
    simp only [pass, unmade hx]

def follow (s : Spec) : Nat → Int × Int
  | 0 => (s.v0, s.v1)
  | n + 1 => ((follow s n).2, s.c1 * (follow s n).2 + s.c2 * (follow s n).1 + s.c0)

theorem follow_holds (s : Spec) : s.Holds fun n => (follow s n.toNat).1 where
  zero := rfl
  one := rfl
  step n hn := by
    obtain ⟨k, rfl⟩ : ∃ k : Nat, n = k + 2 := ⟨(n - 2).toNat, by omega⟩
    have h1 : ((k : Int) + 2).toNat = k + 1 + 1 := by omega
    have h2 : ((k : Int) + 2 - 1).toNat = k + 1 := by omega
    have h3 : ((k : Int) + 2 - 2).toNat = k := by omega
    simp only [h1, h2, h3, follow]

theorem world_exists (F : File) (h : declaredTogether F = true) : Meaningful F := by
  intro val mem log
  let fn : Name → Int → Int := fun f n =>
    match F.spec? f with
    | some s => (follow s n.toNat).1
    | none => 0
  obtain ⟨w, h1, h2, h3, h4⟩ := settle F h ⟨val, fn, mem, fun n => if 1 ≤ n then RulSem.Math.ilog2 n else log n⟩ (by
    intro s hs
    have : F.spec? s.name = some s := find_nodup (·.name) F.specs (declared_parts h).2.1 s hs _ (by simp)
    simp only [fn, this]
    exact follow_holds s) (fun n hn => by simp only [ite_eq_left hn])
  exact ⟨w, h1, h3, h4, fun n hn => by rw [h2.2]; simp only [ite_eq_right (by omega : ¬ 1 ≤ n)]⟩

theorem alter (F : File) (h : declaredTogether F = true) (w : World) (fits : Fits F w) (x : Name)
    (hx : Undeclared F x) (t : Int) : ∃ w', Alters F w w' x t := by
  obtain ⟨w', h1, h2, h3, h4⟩ := settle F h ⟨fun y => if y = x then t else w.val y, w.fn, w.mem, w.log⟩ fits.specs fits.logs
  refine ⟨w', h1, ?_, ?_, h4, h2.1, h2.2⟩
  · rw [h3 x hx]; simp
  · intro y hy hyx
    rw [h3 y hy]; simp [hyx]

theorem alters_self (F : File) (w : World) (fits : Fits F w) (x : Name) : Alters F w w x (w.val x) :=
  ⟨fits, rfl, fun _ _ _ => rfl, fun _ _ _ => rfl, rfl, rfl⟩

theorem closed_parts {F : File} {x : Name} {depends : Node → Bool} (h : closed F x depends = true) :
    Undeclared F x ∧ depends (.name x) = true ∧
    (∀ d ∈ F.decls, depends (.name d.name) = false → ∀ n ∈ d.meaning.uses, depends n = false) ∧
    ∀ s ∈ F.stores, depends (.state s.region (s.before + 1)) = false → ∀ n ∈ s.uses, depends n = false := by
  simp only [closed, Bool.and_eq_true, List.all_eq_true, Bool.or_eq_true, Bool.not_eq_true',
    List.any_eq_false, Option.isNone_iff_eq_none] at h
  obtain ⟨⟨⟨h1, h2⟩, h3⟩, h4⟩ := h
  refine ⟨meaning_none.1 h1, h2, ?_, ?_⟩
  · intro d hd hn n hu
    rcases h3 d hd with h | h
    · simpa using h n hu
    · rw [hn] at h; exact absurd h (by simp)
  · intro s hs hn n hu
    rcases h4 s hs with h | h
    · simpa using h n hu
    · rw [hn] at h; exact absurd h (by simp)

theorem alter_same {F : File} (h : declaredTogether F = true) {w w' : World} (fits : Fits F w) {x : Name} {t : Int}
    (ha : Alters F w w' x t) {depends : Node → Bool} (hc : closed F x depends = true) :
    ∀ node, depends node = false → Same w w' node := by
  obtain ⟨_, _, _, rank, ho⟩ := declared_parts h
  obtain ⟨_, hx, hd, hs⟩ := closed_parts hc
  suffices ∀ n node, rank node < n → depends node = false → Same w w' node from
    fun node hn => this (rank node + 1) node (by omega) hn
  intro n
  induction n with
  | zero => intro node hn; omega
  | succ n ih =>
    intro node hr hn
    constructor
    · rintro y rfl
      cases hm : F.meaning? y with
      | none =>
        refine ha.names y (meaning_none.1 hm) ?_
        rintro rfl
        rw [hx] at hn; exact absurd hn (by simp)
      | some m =>
        obtain ⟨d, hdm, rfl, rfl⟩ := meaning_some hm
        rw [ha.fits.decls d hdm, fits.decls d hdm]
        apply meaning_same ha.fn ha.log
        intro u hu
        have := ordered_name ho hdm hu
        exact ih u (by omega) (hd d hdm hn u hu)
    · rintro region version rfl
      cases hm : F.maker? region version with
      | none => exact ha.states region version (maker_none hm)
      | some s =>
        obtain ⟨hsm, rfl, rfl⟩ := maker_some hm
        have : stored w' s = stored w s := by
          apply stored_same
          intro u hu
          have := ordered_state ho hsm hu
          exact ih u (by omega) (hs s hsm hn u hu)
        funext i
        rw [ha.fits.stores s hsm i, fits.stores s hsm i]
        exact congrFun this i

theorem free_same {F : File} (h : declaredTogether F = true) {w w' : World} (fits : Fits F w) {x : Name} {t : Int}
    (ha : Alters F w w' x t) {depends : Node → Bool} (hc : closed F x depends = true) {f : Lin}
    (hf : free depends f = true) : eval w'.val f = eval w.val f := by
  apply eval_congr
  intro y hy
  simp only [free, List.all_eq_true, Bool.not_eq_true'] at hf
  exact (alter_same h fits ha hc (.name y) (hf y hy)).names y rfl

end RulSem.CrossChecker.Proof
