import RulSem.CrossCheckerPlaced

namespace RulSem.CrossChecker.Proof

def AllValid (F : File) : Prop := ∀ o ∈ F.obligations, Valid F o

theorem closed_same {F : File} {B : Block} {s : Table} (hs : Sorted s) {p : Poly} (hp : isClosed s B p = true)
    {w u : World} {ν μ : Nat → Int} (near : During F B w u) (hν : Models s w ν) (hμ : Models s u μ) :
    worth μ p = worth ν p := by
  simp only [isClosed, List.all_eq_true, Bool.and_eq_true, decide_eq_true_eq, List.contains_iff_mem] at hp
  exact worth_congr fun i hi =>
    models_same hs near.fn near.log hν hμ B.parameters near.parameters i (hp i hi).1 (hp i hi).2

theorem closed_makes {F : File} {B : Block} {s t : Table} {f : Lin} {p : Poly} (hs : Good F s)
    (h : closedForm F s B f = some (t, p)) : Makes F s t p (fun w => eval w.val f) ∧ isClosed t B p = true := by
  simp only [closedForm, Option.bind_eq_bind, Option.bind_eq_some_iff] at h
  obtain ⟨⟨s1, p1⟩, h1, h2⟩ := h
  split at h2
  · simp only [Option.some.injEq, Prod.mk.injEq] at h2
    obtain ⟨rfl, rfl⟩ := h2
    rename_i hc
    exact ⟨normal_makes hs h1, hc⟩
  · simp at h2

def ShowsAtEntry (F : File) (t : Table) (i : Nat) (want : Poly) : Prop :=
  ∀ w ν, Fits F w → Models t w ν → Required F i w → 0 ≤ worth ν want

def Shows (F : File) (t : Table) (i : Nat) (want : Poly) : Prop :=
  ∀ w ν, Fits F w → Models t w ν → Given F i w → 0 ≤ worth ν want

theorem shown_sound {F : File} (valid : AllValid F) {s t : Table} {i : Nat} {want : Poly} (hs : Good F s)
    (h : shown F F.obligations.toArray s i want = some t) : Extends s t ∧ Good F t ∧ Shows F t i want := by
  simp only [shown, Option.bind_eq_bind, Option.bind_eq_some_iff, List.getElem?_toArray] at h
  obtain ⟨o, ho, ⟨s1, p1⟩, h1, h2⟩ := h
  split at h2
  · rename_i hc
    simp only [Option.some.injEq] at h2
    subst h2
    simp only [Bool.and_eq_true, Option.isNone_iff_eq_none, decide_eq_true_eq] at hc
    obtain ⟨hscope, rfl⟩ := hc
    have m := normal_makes hs h1
    refine ⟨m.extends_, m.good, fun w ν hw hν given => ?_⟩
    rw [m.worth w ν hw hν]
    exact valid o (List.mem_of_getElem? ho) w hw (given o ho) (by simp [hscope])
  · simp at h2

theorem hyps_extend {F : File} {B : Block} (hyps : List (Tag × Lin)) (s t : Table) (hs : Good F s)
    (h : closedHyps F B s hyps = some t) : Extends s t ∧ Good F t ∧ ∀ h ∈ hyps, h.1 = .req ∨ h.1 = .law := by
  induction hyps generalizing s with
  | nil =>
    simp only [closedHyps, Option.some.injEq] at h
    subst h; exact ⟨Extends.refl _, hs, by simp⟩
  | cons c rest ih =>
    obtain ⟨tag, f⟩ := c
    simp only [closedHyps, Option.bind_eq_bind, Option.bind_eq_some_iff] at h
    obtain ⟨⟨s1, p1⟩, h1, h2⟩ := h
    split at h2
    · rename_i ht
      have m := (closed_makes hs h1).1
      obtain ⟨e, g, tags⟩ := ih _ m.good h2
      exact ⟨m.extends_.trans e, g, by simpa using ⟨ht, by simpa using tags⟩⟩
    · simp at h2

theorem shown_closed_sound {F : File} (valid : AllValid F) {B : Block} {s t : Table} {i : Nat} {want : Poly}
    (hs : Good F s) (h : shownClosed F F.obligations.toArray s B i want = some t) :
    Extends s t ∧ Good F t ∧ ShowsAtEntry F t i want := by
  simp only [shownClosed, Option.bind_eq_bind, Option.bind_eq_some_iff] at h
  obtain ⟨s1, h1, o, ho, h2⟩ := h
  rw [List.getElem?_toArray] at ho
  obtain ⟨e1, g1, v1⟩ := shown_sound valid hs h1
  obtain ⟨e2, g2, tags⟩ := hyps_extend _ _ _ g1 h2
  refine ⟨e1.trans e2, g2, fun w ν hw hν required => v1 w ν hw (hν.before e2) ?_⟩
  intro o' ho' f hf
  obtain rfl : o = o' := by rw [ho] at ho'; exact Option.some.inj ho'
  obtain ⟨h, hh, hn, rfl⟩ := mem_given.1 hf
  exact required o ho h hh ((tags h hh).resolve_right hn.2)

structure Priced (F : File) (find : Name → Option Block) (Claim : Block → Prop) (s : Table) (G : Block)
    (clause : Poly) : Prop where
  found : find G.name = some G
  costs : Claim G
  worth : ∀ w ν, Fits F w → Models s w ν → Proof.worth ν clause = eval w.val G.clause

theorem Priced.after {F : File} {find : Name → Option Block} {Claim : Block → Prop} {s t : Table} {G : Block}
    {clause : Poly} (h : Priced F find Claim s G clause) (e : Extends s t) : Priced F find Claim t G clause := ⟨h.found, h.costs, fun w ν hw hν => h.worth w ν hw (hν.before e)⟩

def Explained (F : File) (B : Block) (s : Table) (all : Array Measure) (k : Nat) (m : Measure) : Shape → Prop
  | .zero => m.selfs = 0 ∧ ∀ ν, worth ν m.steps = 0
  | .one => m.selfs = 0 ∧ ∀ ν, worth ν m.steps = 1
  | .self => 1 ≤ B.depth ∧ m.selfs = 1 ∧ ∀ ν, worth ν m.steps = 0
  | .seq a b => ∃ p q, a - 1 < k ∧ b - 1 < k ∧ all[a - 1]? = some p ∧ all[b - 1]? = some q ∧
      m.selfs = p.selfs + q.selfs ∧ ∀ ν, worth ν m.steps = worth ν p.steps + worth ν q.steps
  | .alt a b i j _ => ∃ p q, a - 1 < k ∧ b - 1 < k ∧ all[a - 1]? = some p ∧ all[b - 1]? = some q ∧
      p.selfs ≤ m.selfs ∧ q.selfs ≤ m.selfs ∧ ∀ w ν, Fits F w → Models s w ν →
        (Required F i w → worth ν p.steps ≤ worth ν m.steps) ∧ (Required F j w → worth ν q.steps ≤ worth ν m.steps)
  | .loop a count => ∃ p, a - 1 < k ∧ all[a - 1]? = some p ∧ p.selfs = 0 ∧ m.selfs = 0 ∧
      ∀ ν, worth ν m.steps = 1 + count * (worth ν p.steps + 1)
  | .iter a counter i j _ => ∃ p top, a - 1 < k ∧ all[a - 1]? = some p ∧ p.selfs = 0 ∧ m.selfs = 0 ∧
      (∀ ν, worth ν m.steps = 1 + worth ν top * (worth ν p.steps + 1)) ∧
      ∀ w ν, Fits F w → Models s w ν → (Required F i w → 0 ≤ worth ν top) ∧
        ∀ u, During F B w u → Given F j u → u.val counter + 1 ≤ worth ν top
  | .call g i j arguments _ => m.selfs = 0 ∧ ∃ G, F.block? g = some G ∧ Costs F G ∧
      ∀ w ν, Fits F w → Models s w ν → (Required F j w → 0 ≤ worth ν m.steps) ∧
        ∀ u e, During F B w u → Given F i u → Enters F G arguments u e → eval e.val G.clause ≤ worth ν m.steps

theorem Explained.after {F : File} {B : Block} {s t : Table} {all more : Array Measure} {k : Nat} {m : Measure}
    {shape : Shape} (h : Explained F B s all k m shape) (e : Extends s t)
    (keep : ∀ (i : Nat) (x : Measure), all[i]? = some x → more[i]? = some x) : Explained F B t more k m shape := by
  cases shape with
  | zero => exact h
  | one => exact h
  | self => exact h
  | seq a b =>
    obtain ⟨p, q, h1, h2, h3, h4, h5⟩ := h
    exact ⟨p, q, h1, h2, keep _ _ h3, keep _ _ h4, h5⟩
  | alt a b i j bound =>
    obtain ⟨p, q, h1, h2, h3, h4, h5, h6, h7⟩ := h
    exact ⟨p, q, h1, h2, keep _ _ h3, keep _ _ h4, h5, h6, fun w ν hw hν => h7 w ν hw (hν.before e)⟩
  | loop a count =>
    obtain ⟨p, h1, h2, h3⟩ := h
    exact ⟨p, h1, keep _ _ h2, h3⟩
  | iter a counter i j bound =>
    obtain ⟨p, top, h1, h2, h3, h4, h5, h6⟩ := h
    exact ⟨p, top, h1, keep _ _ h2, h3, h4, h5, fun w ν hw hν => h6 w ν hw (hν.before e)⟩
  | call g i j arguments bound =>
    obtain ⟨h1, G, h2, h3, h4⟩ := h
    exact ⟨h1, G, h2, h3, fun w ν hw hν => h4 w ν hw (hν.before e)⟩

theorem repeated_worth {m r : Measure} {count : Poly} (h : repeated m count = some r) :
    m.selfs = 0 ∧ r.selfs = 0 ∧ ∀ ν, worth ν r.steps = 1 + worth ν count * (worth ν m.steps + 1) := by
  simp only [repeated, Option.bind_eq_bind, Option.bind_eq_some_iff] at h
  obtain ⟨each, h1, total, h2, last, h3, h4⟩ := h
  split at h4
  · rename_i hz
    simp only [Option.some.injEq] at h4
    subst h4
    refine ⟨hz, rfl, fun ν => ?_⟩
    simp only [plus_worth ν h3, times_worth ν h2, plus_worth ν h1, worth_cons, worth_nil, factors_nil]; ring
  · simp at h4

theorem arguments_make {F : File} (arguments : List Lin) (s t : Table) (ps : List Poly) (hs : Good F s)
    (h : argumentForms F s arguments = some (t, ps)) : Extends s t ∧ Good F t ∧
      ∀ w ν, Fits F w → Models t w ν → ps.map (worth ν) = arguments.map (eval w.val) := by
  induction arguments generalizing s t ps with
  | nil =>
    simp only [argumentForms, Option.some.injEq, Prod.mk.injEq] at h
    obtain ⟨rfl, rfl⟩ := h
    exact ⟨Extends.refl _, hs, fun _ _ _ _ => rfl⟩
  | cons f rest ih =>
    simp only [argumentForms, Option.bind_eq_bind, Option.bind_eq_some_iff, Option.some.injEq, Prod.mk.injEq] at h
    obtain ⟨⟨s1, p1⟩, h1, ⟨s2, p2⟩, h2, rfl, rfl⟩ := h
    have m := normal_makes hs h1
    obtain ⟨e, g, v⟩ := ih _ _ _ m.good h2
    refine ⟨m.extends_.trans e, g, fun w ν hw hν => ?_⟩
    rw [List.map_cons, List.map_cons, m.worth w ν hw (hν.before e), v w ν hw hν]

theorem zip_values {α β : Type} (f : α → Int) (g : β → Int) (l : List α) (r : List β) (h : l.map f = r.map g) :
    ∀ t ∈ l.zip r, g t.2 = f t.1 := by
  induction l generalizing r with
  | nil => simp
  | cons a l ih =>
    cases r with
    | nil => simp
    | cons b r =>
      simp only [List.map_cons, List.cons.injEq] at h
      intro t ht
      rcases List.mem_cons.1 ht with rfl | ht
      · exact h.1.symm
      · exact ih r h.2 t ht

theorem got_lt {α : Type} {l : Array α} {i : Nat} {x : α} (h : l[i]? = some x) : i < l.size := by
  by_contra hc
  rw [Array.getElem?_eq_none (by omega)] at h
  simp at h

theorem measured_sound {F : File} (valid : AllValid F) {earlier : Clauses} {B : Block} {s t : Table}
    {done : Array Measure} {shape : Shape} {m : Measure} (hs : Good F s)
    (known : ∀ e ∈ earlier, Priced F F.block? (Costs F) s e.1 e.2)
    (h : measured F F.obligations.toArray earlier B s done shape = some (t, m)) :
    Extends s t ∧ Good F t ∧ Explained F B t done done.size m shape := by
  cases shape with
  | zero =>
    simp only [measured, Option.some.injEq, Prod.mk.injEq] at h
    obtain ⟨rfl, rfl⟩ := h
    exact ⟨Extends.refl _, hs, rfl, fun _ => rfl⟩
  | one =>
    simp only [measured, Option.some.injEq, Prod.mk.injEq] at h
    obtain ⟨rfl, rfl⟩ := h
    exact ⟨Extends.refl _, hs, rfl, fun _ => by simp⟩
  | self =>
    simp only [measured] at h
    split at h
    · rename_i hd
      simp only [Option.some.injEq, Prod.mk.injEq] at h
      obtain ⟨rfl, rfl⟩ := h
      exact ⟨Extends.refl _, hs, hd, rfl, fun _ => rfl⟩
    · simp at h
  | seq a b =>
    simp only [measured, Option.bind_eq_bind, Option.bind_eq_some_iff, Option.some.injEq, Prod.mk.injEq] at h
    obtain ⟨p, hp, q, hq, total, ht, rfl, rfl⟩ := h
    exact ⟨Extends.refl _, hs, p, q, got_lt hp, got_lt hq, hp, hq, rfl, fun ν => by rw [plus_worth ν ht]; ring⟩
  | alt a b i j bound =>
    simp only [measured, Option.bind_eq_bind, Option.bind_eq_some_iff, Option.some.injEq, Prod.mk.injEq] at h
    obtain ⟨⟨s1, top⟩, h1, p, hp, q, hq, first, hf, second, hg, s2, h2, s3, h3, rfl, rfl⟩ := h
    have m1 := (closed_makes hs h1).1
    obtain ⟨e2, g2, v2⟩ := shown_closed_sound valid m1.good h2
    obtain ⟨e3, g3, v3⟩ := shown_closed_sound valid g2 h3
    refine ⟨(m1.extends_.trans e2).trans e3, g3, p, q, got_lt hp, got_lt hq, hp, hq, Nat.le_max_left _ _,
      Nat.le_max_right _ _, fun w ν hw hν => ⟨fun given => ?_, fun given => ?_⟩⟩
    · have := v2 w ν hw (hν.before e3) given
      rw [plus_worth ν hf] at this; dsimp only at this ⊢; omega
    · have := v3 w ν hw hν given
      rw [plus_worth ν hg] at this; dsimp only at this ⊢; omega
  | loop a count =>
    simp only [measured, Option.bind_eq_bind, Option.bind_eq_some_iff, Option.some.injEq, Prod.mk.injEq] at h
    obtain ⟨p, hp, c, hc, r, hr, rfl, rfl⟩ := h
    obtain ⟨z1, z2, v⟩ := repeated_worth hr
    refine ⟨Extends.refl _, hs, p, got_lt hp, hp, z1, z2, fun ν => ?_⟩
    rw [v ν, ← capped_some hc, worth_constant]
  | iter a counter i j bound =>
    simp only [measured, Option.bind_eq_bind, Option.bind_eq_some_iff, Option.some.injEq, Prod.mk.injEq] at h
    obtain ⟨⟨s1, top⟩, h1, s2, h2, ⟨s3, c⟩, h3, less, h4, left, h5, s4, h6, p, hp, r, hr, rfl, rfl⟩ := h
    obtain ⟨m1, hclosed⟩ := closed_makes hs h1
    obtain ⟨e2, g2, v2⟩ := shown_closed_sound valid m1.good h2
    have m3 := normal_makes g2 h3
    obtain ⟨e4, g4, v4⟩ := shown_sound valid m3.good h6
    obtain ⟨z1, z2, v⟩ := repeated_worth hr
    have late := (e2.trans m3.extends_).trans e4
    refine ⟨m1.extends_.trans late, g4, p, top, got_lt hp, hp, z1, z2, v, fun w ν hw hν => ⟨?_, ?_⟩⟩
    · exact v2 w ν hw (hν.before (m3.extends_.trans e4))
    · intro u near given
      obtain ⟨μ, hμ⟩ := model_exists g4.sorted u
      have key := v4 u μ near.fits hμ given
      rw [plus_worth μ h5, plus_worth μ h4, m3.worth u μ near.fits (hμ.before e4),
        closed_same m1.good.sorted hclosed near (hν.before late) (hμ.before late)] at key
      simp only [eval_single, worth_cons, worth_nil, factors_nil] at key
      omega
  | call g i j arguments bound =>
    simp only [measured, Option.bind_eq_bind, Option.bind_eq_some_iff] at h
    obtain ⟨⟨G, clause⟩, hG, h⟩ := h
    dsimp only at h
    split at h
    swap
    · simp at h
    simp only [Option.bind_eq_some_iff, Option.some.injEq, Prod.mk.injEq] at h
    obtain ⟨⟨s1, top⟩, h1, ⟨s2, forms⟩, h2, ⟨s3, inside⟩, h3, left, h4, s4, h5, s5, h6, rfl, rfl⟩ := h
    have priced := known _ (List.mem_of_find?_eq_some hG)
    have hname := List.find?_some hG
    simp only [decide_eq_true_eq] at hname
    obtain ⟨m1, hclosed⟩ := closed_makes hs h1
    obtain ⟨e2, g2, v2⟩ := arguments_make _ _ _ _ m1.good h2
    obtain ⟨e3, g3, v3⟩ := placed_sound g2 h3
    obtain ⟨e4, g4, v4⟩ := shown_sound valid g3 h5
    obtain ⟨e5, g5, v5⟩ := shown_closed_sound valid g4 h6
    have late := ((e2.trans e3).trans e4).trans e5
    refine ⟨m1.extends_.trans late, g5, rfl, G, hname ▸ priced.found, priced.costs, fun w ν hw hν => ⟨v5 w ν hw hν, ?_⟩⟩
    intro u e near given enters
    obtain ⟨μ, hμ⟩ := model_exists g5.sorted u
    obtain ⟨κ, hκ⟩ := model_exists g5.sorted e
    have key := v4 u μ near.fits (hμ.before e5) given
    have same := v3 u e μ κ ⟨hμ.before (e4.trans e5), hκ.before (e4.trans e5), enters.fn, enters.log, by
      refine zip_values e.val (worth μ) G.parameters forms ?_
      rw [enters.parameters, v2 u μ near.fits (hμ.before ((e3.trans e4).trans e5))]⟩
    rw [plus_worth μ h4, same, closed_same m1.good.sorted hclosed near (hν.before late) (hμ.before late),
      priced.worth e κ enters.entry.fits (hκ.before (m1.extends_.trans late))] at key
    dsimp only at key ⊢; omega

structure Explains (F : File) (measure : Weigh) (Known : Table → Prop)
    (Means : Table → Array Measure → Nat → Measure → Shape → Prop) : Prop where
  after : ∀ {s t : Table} {all more : Array Measure} {k : Nat} {m : Measure} {shape : Shape}, Means s all k m shape →
    Extends s t → (∀ (i : Nat) (x : Measure), all[i]? = some x → more[i]? = some x) → Means t more k m shape
  known : ∀ {s t : Table}, Known s → Extends s t → Known t
  sound : ∀ {s t : Table} {done : Array Measure} {shape : Shape} {m : Measure}, Good F s → Known s →
    measure s done shape = some (t, m) → Extends s t ∧ Good F t ∧ Means t done done.size m shape

theorem measure_sound {F : File} {measure : Weigh} {Known : Table → Prop}
    {Means : Table → Array Measure → Nat → Measure → Shape → Prop} (x : Explains F measure Known Means)
    (rest : List Shape) (s t : Table) (done all : Array Measure) (hs : Good F s) (known : Known s)
    (h : measureFrom measure rest s done = .ok (t, all)) :
    Extends s t ∧ Good F t ∧ (∀ (i : Nat) (m : Measure), done[i]? = some m → all[i]? = some m) ∧
      ∀ (i : Nat) (shape : Shape), rest[i]? = some shape →
        ∃ m, all[done.size + i]? = some m ∧ Means t all (done.size + i) m shape := by
  induction rest generalizing s done with
  | nil =>
    simp only [measureFrom, Except.ok.injEq, Prod.mk.injEq] at h
    obtain ⟨rfl, rfl⟩ := h
    exact ⟨Extends.refl _, hs, fun _ _ h => h, by simp⟩
  | cons shape rest ih =>
    simp only [measureFrom] at h
    split at h
    swap
    · simp at h
    rename_i s1 m h1
    obtain ⟨e1, g1, x1⟩ := x.sound hs known h1
    obtain ⟨e2, g2, keep, parts⟩ := ih s1 (done.push m) g1 (x.known known e1) h
    have grow : ∀ (i : Nat) (x : Measure), done[i]? = some x → all[i]? = some x := by
      intro i x hx
      apply keep
      have := got_lt hx
      rw [Array.getElem?_push, ite_eq_right (by omega), hx]
    refine ⟨e1.trans e2, g2, grow, ?_⟩
    intro i shape' hi
    cases i with
    | zero =>
      simp only [List.getElem?_cons_zero, Option.some.injEq] at hi
      subst hi
      exact ⟨m, keep _ _ (by simp), x.after x1 e2 grow⟩
    | succ i =>
      simp only [List.getElem?_cons_succ] at hi
      have := parts i shape' hi
      rw [Array.size_push, show done.size + 1 + i = done.size + (i + 1) by omega] at this
      exact this

structure Weighed (F : File) (B : Block) (s : Table) (all : Array Measure) (clause : Poly) (m : Measure) : Prop where
  sorted : Sorted s
  parts : ∀ (i : Nat) (shape : Shape), B.parts[i]? = some shape → ∃ x, all[i]? = some x ∧ Explained F B s all i x shape
  size : ∀ (i : Nat) (x : Measure), all[i]? = some x → ∃ shape, B.parts[i]? = some shape
  body : all[B.body - 1]? = some m
  selfs : m.selfs ≤ 1
  steady : B.depth = 0 ∨ ∀ ν μ, worth ν m.steps = worth μ m.steps
  total : ∀ w ν, Fits F w → Models s w ν → Required F B.shown w →
    (if B.depth = 0 then worth ν m.steps else B.depth * worth ν m.steps) ≤ worth ν clause

variable {F : File} {B : Block} {s : Table} {all : Array Measure} {clause : Poly} {m : Measure}

theorem Weighed.explained (h : Weighed F B s all clause m) {i : Nat} {x : Measure} {shape : Shape}
    (hx : all[i]? = some x) (hs : B.parts[i]? = some shape) : Explained F B s all i x shape := by
  obtain ⟨y, hy, he⟩ := h.parts i shape hs
  rw [hx] at hy
  exact Option.some.inj hy ▸ he

theorem at_entry {w : World} (entry : Entry F B w) {i : Nat} {shape : Shape} (h : B.parts[i]? = some shape) {j : Nat}
    (hj : j ∈ shape.shownAtEntry) : Required F j w :=
  entry.required j (List.mem_cons_of_mem _ (List.mem_flatMap.2 ⟨shape, List.mem_of_getElem? h, hj⟩))

theorem not_negative (h : Weighed F B s all clause m) {w : World} (entry : Entry F B w) {ν : Nat → Int}
    (hν : Models s w ν) (i : Nat) (x : Measure) (hx : all[i]? = some x) : 0 ≤ worth ν x.steps := by
  induction i using Nat.strong_induction_on generalizing x with
  | _ i ih =>
    obtain ⟨shape, hshape⟩ := h.size i x hx
    have he := h.explained hx hshape
    have given := fun j hj => at_entry entry hshape (j := j) hj
    cases shape with
    | zero => rw [he.2]
    | one => rw [he.2]; omega
    | self => rw [he.2.2]
    | seq a b =>
      obtain ⟨p, q, h1, h2, h3, h4, _, h5⟩ := he
      have := ih _ h1 p h3
      have := ih _ h2 q h4
      rw [h5]; omega
    | alt a b i' j bound =>
      obtain ⟨p, q, h1, h2, h3, h4, _, _, h5⟩ := he
      have := ih _ h1 p h3
      have := (h5 w ν entry.fits hν).1 (given i' (by simp [Shape.shownAtEntry]))
      omega
    | loop a count =>
      obtain ⟨p, h1, h2, _, _, h3⟩ := he
      have := ih _ h1 p h2
      have := mul_nonneg (Int.natCast_nonneg count) (by omega : 0 ≤ worth ν p.steps + 1)
      rw [h3]; omega
    | iter a counter i' j bound =>
      obtain ⟨p, top, h1, h2, _, _, h3, h4⟩ := he
      have := ih _ h1 p h2
      have := mul_nonneg ((h4 w ν entry.fits hν).1 (given i' (by simp [Shape.shownAtEntry])))
        (by omega : 0 ≤ worth ν p.steps + 1)
      rw [h3]; omega
    | call g i' j arguments bound =>
      obtain ⟨_, G, _, _, h1⟩ := he
      exact (h1 w ν entry.fits hν).1 (given j (by simp [Shape.shownAtEntry]))

def Within (all : Array Measure) (m : Measure) (ν : Nat → Int) (n : Nat) (t : Nat) : Place → Prop
  | .part p => ∀ x, all[p - 1]? = some x → (t : Int) ≤ worth ν x.steps + x.selfs * ((n - 1 : Nat) * worth ν m.steps)
  | .many p k => ∀ x, all[p - 1]? = some x → x.selfs = 0 → (t : Int) ≤ k * (worth ν x.steps + 1)

theorem takes_within (h : Weighed F B s all clause m) {B' : Block} {n t : Nat} {place : Place} {w : World}
    (run : Takes F B' n place w t) (same : B' = B) (entry : Entry F B w) (ν : Nat → Int) (hν : Models s w ν) :
    Within all m ν n t place := by
  induction run generalizing ν with
  | stop B' n p w =>
    subst same
    intro x hx
    have h1 := not_negative h entry hν _ x hx
    have h2 := not_negative h entry hν _ m h.body
    have := mul_nonneg (Int.natCast_nonneg x.selfs) (mul_nonneg (Int.natCast_nonneg (n - 1)) h2)
    push_cast at *; omega
  | @one B' n p w hp =>
    subst same
    intro x hx
    have he := h.explained hx hp
    have h2 := not_negative h entry hν _ m h.body
    rw [he.1, he.2]; simp
  | @seq B' n p a b c d w hp _ _ ih1 ih2 =>
    subst same
    intro x hx
    obtain ⟨y, z, _, _, h1, h2, h3, h4⟩ := h.explained hx hp
    have i1 := ih1 rfl entry ν hν y h1
    have i2 := ih2 rfl entry ν hν z h2
    rw [h4, h3]; push_cast at *; linarith
  | @left B' n p a b i j t bound w hp _ ih =>
    subst same
    intro x hx
    obtain ⟨y, z, _, _, h1, _, h3, _, h5⟩ := h.explained hx hp
    have i1 := ih rfl entry ν hν y h1
    have := (h5 w ν entry.fits hν).1 (at_entry entry hp (by simp [Shape.shownAtEntry]))
    have h2 := not_negative h entry hν _ m h.body
    have := mul_le_mul_of_nonneg_right (Int.ofNat_le.2 h3) (mul_nonneg (Int.natCast_nonneg (n - 1)) h2)
    omega
  | @right B' n p a b i j t bound w hp _ ih =>
    subst same
    intro x hx
    obtain ⟨y, z, _, _, _, h1, _, h3, h5⟩ := h.explained hx hp
    have i1 := ih rfl entry ν hν z h1
    have := (h5 w ν entry.fits hν).2 (at_entry entry hp (by simp [Shape.shownAtEntry]))
    have h2 := not_negative h entry hν _ m h.body
    have := mul_le_mul_of_nonneg_right (Int.ofNat_le.2 h3) (mul_nonneg (Int.natCast_nonneg (n - 1)) h2)
    omega
  | @loop B' n p a count k t w hp small _ ih =>
    subst same
    intro x hx
    obtain ⟨y, _, h1, h2, h3, h4⟩ := h.explained hx hp
    have i1 := ih rfl entry ν hν y h1 h2
    have := not_negative h entry hν _ y h1
    have := mul_le_mul_of_nonneg_right (Int.ofNat_le.2 small) (by omega : 0 ≤ worth ν y.steps + 1)
    rw [h4, h3]; push_cast at *; simp only [zero_mul, add_zero]; omega
  | @iter B' n p a i j k t counter bound w hp states _ ih =>
    subst same
    intro x hx
    obtain ⟨y, top, _, h1, h2, h3, h4, h5⟩ := h.explained hx hp
    have i1 := ih rfl entry ν hν y h1 h2
    obtain ⟨low, step⟩ := h5 w ν entry.fits hν
    have low := low (at_entry entry hp (by simp [Shape.shownAtEntry]))
    have few : (k : Int) ≤ worth ν top := by
      cases k with
      | zero => exact_mod_cast low
      | succ k =>
        obtain ⟨u, near, value, given⟩ := states k (by omega)
        have := step u near given
        rw [value] at this; push_cast; omega
    have := not_negative h entry hν _ y h1
    have := mul_le_mul_of_nonneg_right few (by omega : 0 ≤ worth ν y.steps + 1)
    rw [h4, h3]; push_cast at *; simp only [zero_mul, add_zero]; omega
  | @call B' G n p i j t g arguments bound w u e hp near given found enters run _ =>
    subst same
    intro x hx
    obtain ⟨h1, G', h2, h3, h4⟩ := h.explained hx hp
    rw [found] at h2
    obtain rfl := Option.some.inj h2
    have := (h4 w ν entry.fits hν).2 u e near given enters
    have := h3 e enters.entry t run
    rw [h1]; push_cast; simp only [zero_mul, add_zero]; omega
  | @self B' n p t w e hp frame entry' _ ih =>
    subst same
    intro x hx
    obtain ⟨h1, h2, h3⟩ := h.explained hx hp
    obtain ⟨μ, hμ⟩ := model_exists h.sorted e
    have i1 := ih rfl entry' μ hμ m h.body
    have low := not_negative h entry' hμ _ m h.body
    have steady := (h.steady.resolve_left (by omega)) ν μ
    rw [h3, h2, steady]
    obtain ⟨n, rfl⟩ : ∃ k, n = k + 1 := ⟨n - 1, by omega⟩
    simp only [Nat.add_sub_cancel] at i1 ⊢
    have h5 := mul_le_mul_of_nonneg_right (Int.ofNat_le.2 h.selfs) (mul_nonneg (Int.natCast_nonneg n) low)
    push_cast at *
    linarith [add_mul (n : Int) 1 (worth μ m.steps)]
  | none B' n p w =>
    intro x hx _
    simp
  | @more B' n p k c d w _ _ ih1 ih2 =>
    intro x hx hz
    have i1 := ih1 same entry ν hν x hx hz
    have i2 := ih2 same entry ν hν x hx
    rw [hz] at i2
    push_cast at *
    linarith [add_mul (k : Int) 1 (worth ν x.steps + 1)]

theorem weighed_costs (h : Weighed F B s all clause m)
    (value : ∀ w ν, Fits F w → Models s w ν → worth ν clause = eval w.val B.clause) : Costs F B := by
  intro w entry t run
  obtain ⟨ν, hν⟩ := model_exists h.sorted w
  have bound := takes_within h run rfl entry ν hν m h.body
  have low := not_negative h entry hν _ m h.body
  have total := h.total w ν entry.fits hν (entry.required _ (by simp [Block.shownAtEntry]))
  rw [value w ν entry.fits hν] at total
  split at total
  · rename_i hd
    rw [hd] at bound
    simp at bound; omega
  · rename_i hd
    obtain ⟨n, hn⟩ : ∃ k, B.depth = k + 1 := ⟨B.depth - 1, by omega⟩
    rw [hn] at bound total
    simp only [Nat.add_sub_cancel] at bound
    have := mul_le_mul_of_nonneg_right (Int.ofNat_le.2 h.selfs) (mul_nonneg (Int.natCast_nonneg n) low)
    push_cast at *
    linarith [add_mul (n : Int) 1 (worth ν m.steps)]

theorem flat_worth {p : Poly} (h : (p.all fun t => t.1.isEmpty) = true) (ν μ : Nat → Int) : worth ν p = worth μ p := by
  induction p with
  | nil => rfl
  | cons t p ih =>
    simp only [List.all_cons, Bool.and_eq_true, List.isEmpty_iff] at h
    simp only [worth_cons, h.1, factors_nil, ih h.2]

theorem total_sound (valid : AllValid F) {t : Table} (hs : Good F s)
    (h : totalShown F F.obligations.toArray B s clause all = some t) : Extends s t ∧ Good F t ∧
      ∃ m, all[B.body - 1]? = some m ∧ m.selfs ≤ 1 ∧ (B.depth = 0 ∨ ∀ ν μ, worth ν m.steps = worth μ m.steps) ∧
        ∀ w ν, Fits F w → Models t w ν → Required F B.shown w →
          (if B.depth = 0 then worth ν m.steps else B.depth * worth ν m.steps) ≤ worth ν clause := by
  simp only [totalShown, Option.bind_eq_bind, Option.bind_eq_some_iff] at h
  obtain ⟨m, hm, body, hb, left, hl, s1, h1, h2⟩ := h
  split at h2
  swap
  · simp at h2
  rename_i hc
  simp only [Option.some.injEq] at h2
  subst h2
  simp only [Bool.and_eq_true, decide_eq_true_eq, Bool.or_eq_true] at hc
  obtain ⟨e, g, v⟩ := shown_closed_sound valid hs h1
  refine ⟨e, g, m, hm, hc.1, hc.2.imp_right flat_worth, fun w ν hw hν given => ?_⟩
  have key := v w ν hw hν given
  rw [plus_worth ν hl] at key
  unfold allFrames at hb
  split at hb <;> rename_i hd
  · simp only [Option.some.injEq] at hb
    subst hb
    rw [ite_eq_left hd]; omega
  · rw [← capped_some hb, worth_scale] at key
    rw [ite_eq_right hd]; omega

theorem measure_size {measure : Weigh} (rest : List Shape) (s t : Table) (done all : Array Measure)
    (h : measureFrom measure rest s done = .ok (t, all)) : all.size = done.size + rest.length := by
  induction rest generalizing s done with
  | nil =>
    simp only [measureFrom, Except.ok.injEq, Prod.mk.injEq] at h
    obtain ⟨rfl, rfl⟩ := h
    simp
  | cons shape rest ih =>
    simp only [measureFrom] at h
    split at h
    · rw [ih _ _ h, Array.size_push, List.length_cons]; omega
    · simp at h

structure Read (F : File) (B : Block) (total : Table → Poly → Array Measure → Option Table)
    (Means : Table → Array Measure → Nat → Measure → Shape → Prop) (s t u : Table) (clause : Poly)
    (all : Array Measure) : Prop where
  before : Extends s t
  good : Good F t
  worth : ∀ w ν, Fits F w → Models t w ν → Proof.worth ν clause = eval w.val B.clause
  parts : ∀ (i : Nat) (shape : Shape), B.parts[i]? = some shape → ∃ m, all[i]? = some m ∧ Means t all i m shape
  size : ∀ (i : Nat) (m : Measure), all[i]? = some m → ∃ shape, B.parts[i]? = some shape
  total : total t clause all = some u

theorem block_read {measure : Weigh} {total : Table → Poly → Array Measure → Option Table} {Known : Table → Prop}
    {Means : Table → Array Measure → Nat → Measure → Shape → Prop} (x : Explains F measure Known Means)
    {earlier : Clauses} {t : Table} (hs : Good F s) (known : Known s)
    (h : countBlock F measure total earlier s B = .ok (t, clause)) :
    (∀ e ∈ earlier, e.1.name ≠ B.name) ∧ ∃ s2 all, Read F B total Means s s2 t clause all := by
  unfold countBlock at h
  split at h
  · simp at h
  rename_i s1 c h1
  split at h1
  · simp at h1
  rename_i fresh
  simp only [Bool.not_eq_true, List.any_eq_false, decide_eq_true_eq] at fresh
  have m1 := (closed_makes hs h1).1
  split at h
  · simp at h
  · simp at h
  · simp at h
  rename_i used s2 all hused h2
  split at h
  swap
  · simp at h
  rename_i s3 h3
  split at h
  · simp at h
  simp only [Except.ok.injEq, Prod.mk.injEq] at h
  obtain ⟨rfl, rfl⟩ := h
  obtain ⟨e2, g2, _, parts⟩ := measure_sound x _ _ _ _ _ m1.good (x.known known m1.extends_) h2
  have size := measure_size _ _ _ _ _ h2
  refine ⟨fresh, s2, all, m1.extends_.trans e2, g2, fun w ν hw hν => m1.worth w ν hw (hν.before e2), ?_, ?_, h3⟩
  · intro i shape hi
    obtain ⟨m, hm, he⟩ := parts i shape hi
    simp only [List.size_toArray, List.length_nil, Nat.zero_add] at hm he
    exact ⟨m, hm, he⟩
  · intro i m hm
    have := got_lt hm
    simp only [List.size_toArray, List.length_nil, Nat.zero_add] at size
    exact ⟨B.parts[i], List.getElem?_eq_getElem (by omega)⟩

theorem upper_explains (valid : AllValid F) (earlier : Clauses) (B : Block) :
    Explains F (measured F F.obligations.toArray earlier B)
      (fun s => ∀ e ∈ earlier, Priced F F.block? (Costs F) s e.1 e.2) (Explained F B) where
  after h e keep := h.after e keep
  known h e := fun c hc => (h c hc).after e
  sound hs known h := measured_sound valid hs known h

theorem upper_sound (valid : AllValid F) {earlier : Clauses} {t : Table} (hs : Good F s)
    (known : ∀ e ∈ earlier, Priced F F.block? (Costs F) s e.1 e.2)
    (h : countUpper F F.obligations.toArray earlier s B = .ok (t, clause)) :
    Extends s t ∧ Good F t ∧ (∀ e ∈ earlier, e.1.name ≠ B.name) ∧ Costs F B ∧
      ∀ w ν, Fits F w → Models t w ν → worth ν clause = eval w.val B.clause := by
  obtain ⟨fresh, s2, all, r⟩ := block_read (upper_explains valid earlier B) hs known h
  obtain ⟨e3, g3, m, h4, h5, h6, h7⟩ := total_sound valid r.good r.total
  have value : ∀ w ν, Fits F w → Models t w ν → worth ν clause = eval w.val B.clause :=
    fun w ν hw hν => r.worth w ν hw (hν.before e3)
  refine ⟨r.before.trans e3, g3, fresh, ?_, value⟩
  refine weighed_costs (s := t) (all := all) (m := m) ⟨g3.sorted, ?_, r.size, h4, h5, h6, h7⟩ value
  intro i shape hi
  obtain ⟨x, hx, he⟩ := r.parts i shape hi
  exact ⟨x, hx, he.after e3 fun _ _ h => h⟩

end RulSem.CrossChecker.Proof
