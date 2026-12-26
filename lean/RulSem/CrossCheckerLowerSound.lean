import RulSem.CrossCheckerCostSound

namespace RulSem.CrossChecker.Proof

def LowerExplained (F : File) (B : Block) (s : Table) (all : Array Measure) (m : Measure) : Shape → Prop
  | .zero => ∀ ν, worth ν m.steps = 0
  | .one => ∀ ν, worth ν m.steps = 1
  | .seq a b => ∃ p q, all[a - 1]? = some p ∧ all[b - 1]? = some q ∧
      ∀ ν, worth ν m.steps = worth ν p.steps + worth ν q.steps
  | .alt a b i j _ => ∃ p q, all[a - 1]? = some p ∧ all[b - 1]? = some q ∧ ∀ w ν, Fits F w → Models s w ν →
      (Required F i w → worth ν m.steps ≤ worth ν p.steps) ∧ (Required F j w → worth ν m.steps ≤ worth ν q.steps)
  | .iter a counter i j _ => ∃ p top, all[a - 1]? = some p ∧
      (∀ ν, worth ν m.steps = 1 + worth ν top * (worth ν p.steps + 1)) ∧
      ∀ w ν, Fits F w → Models s w ν → (Required F i w → 0 ≤ worth ν top) ∧
        ∀ u, During F B w u → Given F j u → worth ν top ≤ u.val counter
  | .call g i _ arguments _ => ∃ G, F.lower? g = some G ∧ CostsAtLeast F G ∧ ∀ w ν, Fits F w → Models s w ν →
      ∀ u e, During F B w u → Given F i u → Enters F G arguments u e → worth ν m.steps ≤ eval e.val G.clause
  | .loop _ _ => False
  | .self => False

theorem LowerExplained.after {F : File} {B : Block} {s t : Table} {all more : Array Measure} {m : Measure}
    {shape : Shape} (h : LowerExplained F B s all m shape) (e : Extends s t)
    (keep : ∀ (i : Nat) (x : Measure), all[i]? = some x → more[i]? = some x) : LowerExplained F B t more m shape := by
  cases shape with
  | zero => exact h
  | one => exact h
  | self => exact h
  | loop a count => exact h
  | seq a b =>
    obtain ⟨p, q, h1, h2, h3⟩ := h
    exact ⟨p, q, keep _ _ h1, keep _ _ h2, h3⟩
  | alt a b i j bound =>
    obtain ⟨p, q, h1, h2, h3⟩ := h
    exact ⟨p, q, keep _ _ h1, keep _ _ h2, fun w ν hw hν => h3 w ν hw (hν.before e)⟩
  | iter a counter i j bound =>
    obtain ⟨p, top, h1, h2, h3⟩ := h
    exact ⟨p, top, keep _ _ h1, h2, fun w ν hw hν => h3 w ν hw (hν.before e)⟩
  | call g i j arguments bound =>
    obtain ⟨G, h1, h2, h3⟩ := h
    exact ⟨G, h1, h2, fun w ν hw hν => h3 w ν hw (hν.before e)⟩

theorem lower_measured_sound {F : File} (valid : AllValid F) {earlier : Clauses} {B : Block} {s t : Table}
    {done : Array Measure} {shape : Shape} {m : Measure} (hs : Good F s)
    (known : ∀ e ∈ earlier, Priced F F.lower? (CostsAtLeast F) s e.1 e.2)
    (h : lowerMeasured F F.obligations.toArray earlier B s done shape = some (t, m)) :
    Extends s t ∧ Good F t ∧ LowerExplained F B t done m shape := by
  cases shape with
  | zero =>
    simp only [lowerMeasured, Option.some.injEq, Prod.mk.injEq] at h
    obtain ⟨rfl, rfl⟩ := h
    exact ⟨Extends.refl _, hs, fun _ => rfl⟩
  | one =>
    simp only [lowerMeasured, Option.some.injEq, Prod.mk.injEq] at h
    obtain ⟨rfl, rfl⟩ := h
    exact ⟨Extends.refl _, hs, fun _ => by simp⟩
  | self => simp [lowerMeasured] at h
  | loop a count => simp [lowerMeasured] at h
  | seq a b =>
    simp only [lowerMeasured, Option.bind_eq_bind, Option.bind_eq_some_iff, Option.some.injEq, Prod.mk.injEq] at h
    obtain ⟨p, hp, q, hq, total, ht, rfl, rfl⟩ := h
    exact ⟨Extends.refl _, hs, p, q, hp, hq, fun ν => by rw [plus_worth ν ht]; ring⟩
  | alt a b i j bound =>
    simp only [lowerMeasured, Option.bind_eq_bind, Option.bind_eq_some_iff, Option.some.injEq, Prod.mk.injEq] at h
    obtain ⟨⟨s1, top⟩, h1, p, hp, q, hq, first, hf, second, hg, s2, h2, s3, h3, rfl, rfl⟩ := h
    have m1 := (closed_makes hs h1).1
    obtain ⟨e2, g2, v2⟩ := shown_closed_sound valid m1.good h2
    obtain ⟨e3, g3, v3⟩ := shown_closed_sound valid g2 h3
    refine ⟨(m1.extends_.trans e2).trans e3, g3, p, q, hp, hq, fun w ν hw hν => ⟨fun given => ?_, fun given => ?_⟩⟩
    · have := v2 w ν hw (hν.before e3) given
      rw [plus_worth ν hf] at this; dsimp only at this ⊢; omega
    · have := v3 w ν hw hν given
      rw [plus_worth ν hg] at this; dsimp only at this ⊢; omega
  | iter a counter i j bound =>
    simp only [lowerMeasured, Option.bind_eq_bind, Option.bind_eq_some_iff, Option.some.injEq, Prod.mk.injEq] at h
    obtain ⟨⟨s1, top⟩, h1, s2, h2, ⟨s3, c⟩, h3, left, h5, s4, h6, p, hp, r, hr, rfl, rfl⟩ := h
    obtain ⟨m1, hclosed⟩ := closed_makes hs h1
    obtain ⟨e2, g2, v2⟩ := shown_closed_sound valid m1.good h2
    have m3 := normal_makes g2 h3
    obtain ⟨e4, g4, v4⟩ := shown_sound valid m3.good h6
    have late := (e2.trans m3.extends_).trans e4
    refine ⟨m1.extends_.trans late, g4, p, top, hp, (repeated_worth hr).2.2, fun w ν hw hν => ⟨?_, ?_⟩⟩
    · exact v2 w ν hw (hν.before (m3.extends_.trans e4))
    · intro u near given
      obtain ⟨μ, hμ⟩ := model_exists g4.sorted u
      have key := v4 u μ near.fits hμ given
      rw [plus_worth μ h5, m3.worth u μ near.fits (hμ.before e4),
        closed_same m1.good.sorted hclosed near (hν.before late) (hμ.before late)] at key
      simp only [eval_single] at key
      omega
  | call g i j arguments bound =>
    simp only [lowerMeasured, Option.bind_eq_bind, Option.bind_eq_some_iff] at h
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
    obtain ⟨e5, g5, _⟩ := shown_closed_sound valid g4 h6
    have late := ((e2.trans e3).trans e4).trans e5
    refine ⟨m1.extends_.trans late, g5, G, hname ▸ priced.found, priced.costs, ?_⟩
    intro w ν hw hν u e near given enters
    obtain ⟨μ, hμ⟩ := model_exists g5.sorted u
    obtain ⟨κ, hκ⟩ := model_exists g5.sorted e
    have key := v4 u μ near.fits (hμ.before e5) given
    have same := v3 u e μ κ ⟨hμ.before (e4.trans e5), hκ.before (e4.trans e5), enters.fn, enters.log, by
      refine zip_values e.val (worth μ) G.parameters forms ?_
      rw [enters.parameters, v2 u μ near.fits (hμ.before ((e3.trans e4).trans e5))]⟩
    rw [plus_worth μ h4, same, closed_same m1.good.sorted hclosed near (hν.before late) (hμ.before late),
      priced.worth e κ enters.entry.fits (hκ.before (m1.extends_.trans late))] at key
    dsimp only at key ⊢; omega

variable {F : File} {B : Block} {s : Table} {all : Array Measure} {clause : Poly}

def Reaches (all : Array Measure) (ν : Nat → Int) (t : Nat) : Place → Prop
  | .part p => ∀ x, all[p - 1]? = some x → worth ν x.steps ≤ t
  | .many p k => ∀ x, all[p - 1]? = some x → k * (worth ν x.steps + 1) ≤ t

theorem completes_reaches
    (parts : ∀ (i : Nat) (shape : Shape), B.parts[i]? = some shape →
      ∃ x, all[i]? = some x ∧ LowerExplained F B s all x shape)
    {B' : Block} {t : Nat} {place : Place} {w : World} (run : Completes F B' place w t) (same : B' = B)
    (entry : Entry F B w) (ν : Nat → Int) (hν : Models s w ν) : Reaches all ν t place := by
  have explained : ∀ {i : Nat} {x : Measure} {shape : Shape}, all[i]? = some x → B.parts[i]? = some shape →
      LowerExplained F B s all x shape := by
    intro i x shape hx hs
    obtain ⟨y, hy, he⟩ := parts i shape hs
    rw [hx] at hy
    exact Option.some.inj hy ▸ he
  induction run with
  | zero hp =>
    subst same
    intro x hx
    rw [explained hx hp ν]; simp
  | one hp =>
    subst same
    intro x hx
    rw [explained hx hp ν]; simp
  | seq hp _ _ ih1 ih2 =>
    subst same
    intro x hx
    obtain ⟨y, z, h1, h2, h3⟩ := explained hx hp
    have i1 := ih1 rfl entry hν y h1
    have i2 := ih2 rfl entry hν z h2
    rw [h3]; push_cast; omega
  | left hp _ ih =>
    subst same
    intro x hx
    obtain ⟨y, z, h1, _, h3⟩ := explained hx hp
    exact ((h3 _ ν entry.fits hν).1 (at_entry entry hp (by simp [Shape.shownAtEntry]))).trans (ih rfl entry hν y h1)
  | right hp _ ih =>
    subst same
    intro x hx
    obtain ⟨y, z, _, h2, h3⟩ := explained hx hp
    exact ((h3 _ ν entry.fits hν).2 (at_entry entry hp (by simp [Shape.shownAtEntry]))).trans (ih rfl entry hν z h2)
  | @iter B' p a i j k t counter bound w u hp near left facts _ ih =>
    subst same
    intro x hx
    obtain ⟨y, top, h1, h2, h3⟩ := explained hx hp
    have i1 := ih rfl entry hν y h1
    obtain ⟨low, few⟩ := h3 w ν entry.fits hν
    have low := low (at_entry entry hp (by simp [Shape.shownAtEntry]))
    have few := few u near facts
    rw [left] at few
    rw [h2]; push_cast
    rcases le_total 0 (worth ν y.steps + 1) with pos | neg
    · have := mul_le_mul_of_nonneg_right few pos
      omega
    · have := mul_nonpos_of_nonneg_of_nonpos low neg
      omega
  | @call B' G p i j t g arguments bound w u e hp near facts found enters run _ =>
    subst same
    intro x hx
    obtain ⟨G', h1, h2, h3⟩ := explained hx hp
    rw [found] at h1
    obtain rfl := Option.some.inj h1
    exact (h3 w ν entry.fits hν u e near facts enters).trans (h2 e enters.entry t run)
  | uncounted extra _ ih =>
    intro x hx
    have := ih same entry hν x hx
    push_cast; omega
  | none B' p w =>
    intro x _
    simp
  | more _ _ ih1 ih2 =>
    intro x hx
    have i1 := ih1 same entry hν x hx
    have i2 := ih2 same entry hν x hx
    push_cast
    linarith

theorem lower_total_sound (valid : AllValid F) {t : Table} (hs : Good F s)
    (h : lowerTotalShown F F.obligations.toArray B s clause all = some t) : Extends s t ∧ Good F t ∧
      ∃ m, all[B.body - 1]? = some m ∧
        ∀ w ν, Fits F w → Models t w ν → Required F B.shown w → worth ν clause ≤ worth ν m.steps := by
  simp only [lowerTotalShown, Option.bind_eq_bind, Option.bind_eq_some_iff] at h
  obtain ⟨m, hm, left, hl, h1⟩ := h
  obtain ⟨e, g, v⟩ := shown_closed_sound valid hs h1
  refine ⟨e, g, m, hm, fun w ν hw hν given => ?_⟩
  have key := v w ν hw hν given
  rw [plus_worth ν hl] at key
  omega

theorem lower_explains (valid : AllValid F) (earlier : Clauses) (B : Block) :
    Explains F (lowerMeasured F F.obligations.toArray earlier B)
      (fun s => ∀ e ∈ earlier, Priced F F.lower? (CostsAtLeast F) s e.1 e.2)
      (fun s all _ m shape => LowerExplained F B s all m shape) where
  after h e keep := h.after e keep
  known h e := fun c hc => (h c hc).after e
  sound hs known h := lower_measured_sound valid hs known h

theorem lower_sound (valid : AllValid F) {earlier : Clauses} {t : Table} (hs : Good F s)
    (known : ∀ e ∈ earlier, Priced F F.lower? (CostsAtLeast F) s e.1 e.2)
    (h : countLower F F.obligations.toArray earlier s B = .ok (t, clause)) :
    Extends s t ∧ Good F t ∧ (∀ e ∈ earlier, e.1.name ≠ B.name) ∧ CostsAtLeast F B ∧
      ∀ w ν, Fits F w → Models t w ν → worth ν clause = eval w.val B.clause := by
  obtain ⟨fresh, s2, all, r⟩ := block_read (lower_explains valid earlier B) hs known h
  obtain ⟨e3, g3, m, h4, h5⟩ := lower_total_sound valid r.good r.total
  have value : ∀ w ν, Fits F w → Models t w ν → worth ν clause = eval w.val B.clause :=
    fun w ν hw hν => r.worth w ν hw (hν.before e3)
  refine ⟨r.before.trans e3, g3, fresh, ?_, value⟩
  intro w entry k run
  obtain ⟨ν, hν⟩ := model_exists g3.sorted w
  have reached := completes_reaches r.parts run rfl entry ν (hν.before e3) m h4
  have total := h5 w ν entry.fits hν (entry.required _ (by simp [Block.shownAtEntry]))
  rw [value w ν entry.fits hν] at total
  exact total.trans reached

theorem found_first {pick : CostBlock → Option Block} {before rest : List CostBlock} {c : CostBlock}
    {earlier : Clauses} (hc : pick c = some B) (names : ∀ G ∈ before.filterMap pick, ∃ e ∈ earlier, e.1.name = G.name)
    (fresh : ∀ e ∈ earlier, e.1.name ≠ B.name) :
    ((before ++ c :: rest).filterMap pick).find? (fun G => G.name = B.name) = some B := by
  rw [List.filterMap_append, List.filterMap_cons_some hc, List.find?_append, List.find?_eq_none.2, Option.none_or]
  · simp
  · intro G hG
    obtain ⟨e, he, hname⟩ := names G hG
    simp only [decide_eq_true_eq]
    rw [← hname]; exact fresh e he

theorem names_grow {pick : CostBlock → Option Block} {before : List CostBlock} {c : CostBlock} {earlier : Clauses}
    (hc : pick c = some B) (names : ∀ G ∈ before.filterMap pick, ∃ e ∈ earlier, e.1.name = G.name) :
    ∀ G ∈ (before ++ [c]).filterMap pick, ∃ e ∈ (B, clause) :: earlier, e.1.name = G.name := by
  intro G hG
  rw [List.filterMap_append, List.filterMap_cons_some hc] at hG
  rcases List.mem_append.1 hG with hG | hG
  · obtain ⟨e, he, hn⟩ := names G hG
    exact ⟨e, List.mem_cons_of_mem _ he, hn⟩
  · simp only [List.filterMap_nil, List.mem_singleton] at hG
    exact ⟨(B, clause), by simp, by rw [hG]⟩

theorem names_stay {pick : CostBlock → Option Block} {before : List CostBlock} {c : CostBlock} {earlier : Clauses}
    (hc : pick c = none) (names : ∀ G ∈ before.filterMap pick, ∃ e ∈ earlier, e.1.name = G.name) :
    ∀ G ∈ (before ++ [c]).filterMap pick, ∃ e ∈ earlier, e.1.name = G.name := by
  rwa [List.filterMap_append, List.filterMap_cons_none hc, List.filterMap_nil, List.append_nil]

theorem count_sound (valid : AllValid F) (rest before : List CostBlock) (uppers lowers : Clauses) (s : Table)
    (split : F.costs = before ++ rest) (hs : Good F s)
    (known : ∀ e ∈ uppers, Priced F F.block? (Costs F) s e.1 e.2)
    (knownLower : ∀ e ∈ lowers, Priced F F.lower? (CostsAtLeast F) s e.1 e.2)
    (names : ∀ G ∈ before.filterMap CostBlock.upper?, ∃ e ∈ uppers, e.1.name = G.name)
    (namesLower : ∀ G ∈ before.filterMap CostBlock.lower?, ∃ e ∈ lowers, e.1.name = G.name)
    (h : countFrom F F.obligations.toArray rest uppers lowers s = none) :
    (∀ B ∈ rest.filterMap CostBlock.upper?, Costs F B) ∧ ∀ B ∈ rest.filterMap CostBlock.lower?, CostsAtLeast F B := by
  induction rest generalizing before uppers lowers s with
  | nil => simp
  | cons c rest ih =>
    cases c with
    | upper B =>
      simp only [countFrom] at h
      split at h
      · simp at h
      rename_i s1 clause h1
      obtain ⟨e1, g1, fresh, costs, value⟩ := upper_sound valid hs known h1
      have found : F.block? B.name = some B := by
        rw [File.block?, File.blocks, split]
        exact found_first rfl names fresh
      have later := ih (before ++ [.upper B]) ((B, clause) :: uppers) lowers s1 (by simp [split]) g1
        (by
          intro e he
          rcases List.mem_cons.1 he with rfl | he
          · exact ⟨found, costs, value⟩
          · exact (known e he).after e1)
        (fun e he => (knownLower e he).after e1) (names_grow rfl names) (names_stay rfl namesLower) h
      refine ⟨?_, by simpa [CostBlock.lower?] using later.2⟩
      intro G hG
      rw [List.filterMap_cons_some (f := CostBlock.upper?) (b := B) rfl] at hG
      rcases List.mem_cons.1 hG with rfl | hG
      · exact costs
      · exact later.1 G hG
    | lower B =>
      simp only [countFrom] at h
      split at h
      · simp at h
      rename_i s1 clause h1
      obtain ⟨e1, g1, fresh, costs, value⟩ := lower_sound valid hs knownLower h1
      have found : F.lower? B.name = some B := by
        rw [File.lower?, File.lowers, split]
        exact found_first rfl namesLower fresh
      have later := ih (before ++ [.lower B]) uppers ((B, clause) :: lowers) s1 (by simp [split]) g1
        (fun e he => (known e he).after e1)
        (by
          intro e he
          rcases List.mem_cons.1 he with rfl | he
          · exact ⟨found, costs, value⟩
          · exact (knownLower e he).after e1)
        (names_stay rfl names) (names_grow rfl namesLower) h
      refine ⟨by simpa [CostBlock.upper?] using later.1, ?_⟩
      intro G hG
      rw [List.filterMap_cons_some (f := CostBlock.lower?) (b := B) rfl] at hG
      rcases List.mem_cons.1 hG with rfl | hG
      · exact costs
      · exact later.2 G hG

theorem blocks_sound (valid : AllValid F) (h : countFault F = none) :
    (∀ B ∈ F.blocks, Costs F B) ∧ ∀ B ∈ F.lowers, CostsAtLeast F B :=
  count_sound valid F.costs [] [] [] {} rfl (good_empty F) (by simp) (by simp) (by simp) (by simp) h

end RulSem.CrossChecker.Proof
