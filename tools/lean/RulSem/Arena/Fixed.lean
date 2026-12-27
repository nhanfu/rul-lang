import RulSem.Arena.Model

namespace RulSem.Arena

open World

set_option linter.unusedSectionVars false

variable {H : Type} [DecidableEq H]

theorem put_same {A B : Type} [DecidableEq A] (f : A → B) (k : A) (v : B) : put f k v k = v := by
  simp [put]

theorem put_other {A B : Type} [DecidableEq A] (f : A → B) (k x : A) (v : B) (n : x ≠ k) :
    put f k v x = f x := by
  simp [put, n]

theorem free_some (w : World H) (r : Nat) (e : w.free = some r) :
    w.used r = false ∧ 1 ≤ r ∧ r ≤ ROWS := by
  unfold World.free at e
  have a := List.find?_some e
  have b := List.mem_of_find?_eq_some e
  simp only [List.mem_map, List.mem_range] at b
  obtain ⟨x, hx, rfl⟩ := b
  refine ⟨by simpa using a, by omega, by omega⟩

theorem size_le (w : World H) (v : Table w) (h : H) : w.size h ≤ BLOCK := by
  unfold World.size
  split
  · exact Nat.zero_le _
  · exact v.len_le _

theorem row_range (w : World H) (v : Table w) (h : H) (n : w.row h ≠ 0) :
    1 ≤ w.row h ∧ w.row h ≤ ROWS := v.used_range _ (v.row_used h n)

theorem room_some (w : World H) (v : Table w) (h : H) (r : Nat) (e : w.room h = some r) :
    1 ≤ r ∧ r ≤ ROWS ∧ (w.row h = r ∨ (w.row h = 0 ∧ w.used r = false)) := by
  unfold World.room at e
  split at e
  · next z =>
    have := free_some w r e
    exact ⟨this.2.1, this.2.2, Or.inr ⟨z, this.1⟩⟩
  · next z =>
    have q : w.row h = r := by simpa using e
    have := row_range w v h z
    rw [q] at this
    exact ⟨this.1, this.2, Or.inl q⟩

theorem room_alone (w : World H) (v : Inv w) (h g : H) (r : Nat) (e : w.room h = some r)
    (n : g ≠ h) : w.row g ≠ r := by
  intro q
  obtain ⟨p, _, c⟩ := room_some w v.toTable h r e
  have z : w.row g ≠ 0 := by omega
  rcases c with c | ⟨_, c⟩
  · exact n (v.row_inj g h z (by omega))
  · have := v.row_used g z
    rw [q, c] at this
    exact Bool.noConfusion this

theorem hold_inv (w : World H) (v : Inv w) (h : H) (r n : Nat) (m : Nat → UInt8)
    (e : w.room h = some r) (l : n ≤ BLOCK) : Inv (w.hold h r n m) := by
  obtain ⟨p1, p2, c⟩ := room_some w v.toTable h r e
  have al := fun g => room_alone w v h g r e
  constructor
  · constructor
    · intro g z
      simp only [World.hold, put] at z ⊢
      by_cases q : g = h
      · simp [q]
      · simp only [q, ite_false] at z ⊢
        simp [al g q, v.row_used g z]
    · intro s z
      simp only [World.hold, put] at z
      by_cases q : s = r
      · subst q; exact ⟨p1, p2⟩
      · simp only [q, ite_false] at z
        exact v.used_range s z
    · intro s z
      simp only [World.hold, put] at z ⊢
      by_cases q : s = r
      · exact ⟨h, by simp [q]⟩
      · simp only [q, ite_false] at z
        obtain ⟨g, hg⟩ := v.used_held s z
        have s1 := (v.used_range s z).1
        refine ⟨g, ?_⟩
        by_cases k : g = h
        · subst k
          rcases c with c | ⟨c, _⟩ <;> omega
        · simp [k, hg]
    · intro s
      simp only [World.hold, put]
      split
      · exact l
      · exact v.len_le s
    · intro s z
      simp only [World.hold, put] at z ⊢
      by_cases q : s = r
      · simp [q] at z
      · simp only [q, ite_false] at z ⊢
        exact v.len_free s z
  · intro a b z q
    simp only [World.hold, put] at z q
    by_cases ha : a = h <;> by_cases hb : b = h
    · rw [ha, hb]
    · simp only [ha, hb, ite_true, ite_false] at q
      exact absurd q.symm (al b hb)
    · simp only [ha, hb, ite_true, ite_false] at q
      exact absurd q (al a ha)
    · simp only [ha, hb, ite_false] at z q
      exact v.row_inj a b z q

theorem clear_inv (w : World H) (v : Inv w) (h : H) : Inv (w.clear h) := by
  unfold World.clear
  split
  · exact v
  · refine ⟨⟨v.row_used, v.used_range, v.used_held, ?_, ?_⟩, v.row_inj⟩
    · intro s
      simp only [put]
      split
      · exact Nat.zero_le _
      · exact v.len_le s
    · intro s z
      simp only [put]
      split
      · rfl
      · exact v.len_free s z

theorem drop_inv (w : World H) (v : Inv w) (h : H) : Inv (w.drop h) := by
  unfold World.drop
  split
  · exact v
  · next nz =>
    have al : ∀ g, g ≠ h → w.row g ≠ 0 → w.row g ≠ w.row h := fun g k z q => k (v.row_inj g h z q)
    constructor
    · constructor
      · intro g z
        simp only [put] at z ⊢
        by_cases q : g = h
        · simp [q] at z
        · simp only [q, ite_false] at z ⊢
          simp [al g q z, v.row_used g z]
      · intro s z
        simp only [put] at z
        split at z
        · exact Bool.noConfusion z
        · exact v.used_range s z
      · intro s z
        simp only [put] at z ⊢
        split at z
        · exact Bool.noConfusion z
        · next k =>
          obtain ⟨g, hg⟩ := v.used_held s z
          refine ⟨g, ?_⟩
          have : g ≠ h := fun q => k (by rw [← hg, q])
          simp [this, hg]
      · intro s
        simp only [put]
        split
        · exact Nat.zero_le _
        · exact v.len_le s
      · intro s z
        simp only [put] at z ⊢
        split
        · rfl
        · next k =>
          simp only [k, ite_false] at z
          exact v.len_free s z
    · intro a b z q
      simp only [put] at z q
      by_cases ha : a = h
      · simp [ha] at z
      · simp only [ha, ite_false] at z q
        by_cases hb : b = h
        · simp only [hb, ite_true] at q
          exact absurd q z
        · simp only [hb, ite_false] at q
          exact v.row_inj a b z q

theorem swap_row (w : World H) (a b g : H) :
    put (put w.row a (w.row b)) b (w.row a) g =
      w.row (if g = b then a else if g = a then b else g) := by
  simp only [put]
  split
  · rfl
  · split <;> rfl

theorem swap_inv (w : World H) (v : Inv w) (a b : H) :
    Inv ({ w with row := put (put w.row a (w.row b)) b (w.row a) } : World H) := by
  refine ⟨⟨?_, v.used_range, ?_, v.len_le, v.len_free⟩, ?_⟩
  · intro g z
    simp only [swap_row] at z ⊢
    exact v.row_used _ z
  · intro s z
    obtain ⟨g, hg⟩ := v.used_held s z
    refine ⟨if g = b then a else if g = a then b else g, ?_⟩
    simp only [swap_row]
    rw [← hg]
    congr 1
    by_cases x : g = b <;> by_cases y : g = a <;> simp_all
  · intro g k z q
    simp only [swap_row] at z q
    have e := v.row_inj _ _ z q
    by_cases x : g = b <;> by_cases y : g = a <;> by_cases x' : k = b <;> by_cases y' : k = a <;>
      simp_all

theorem fixed_init : Inv (World.zero : World H) := by
  constructor
  · constructor <;> simp [World.zero]
  · simp [World.zero]

theorem fixed_step (w : World H) (o : Op H) : Inv w → Inv (w.step o).1 := by
  intro v
  cases o with
  | push h c =>
    simp only [World.step]
    split
    · next l =>
      split
      · exact v
      · next r e => exact hold_inv w v h r _ _ e (by omega)
    · exact v
  | «at» h i => exact v
  | len h => exact v
  | clear h => exact clear_inv w v h
  | copy to src =>
    simp only [World.step]
    split
    · exact v
    · split
      · exact clear_inv w v to
      · split
        · exact v
        · next r e => exact hold_inv w v to r _ _ e (size_le w v.toTable src)
  | eq a b => exact v
  | swap a b => exact swap_inv w v a b
  | drop h => exact drop_inv w v h

theorem run_inv (l : List (Op H)) : ∀ w : World H, Inv w → Inv (w.run l) := by
  induction l with
  | nil => intro w v; exact v
  | cons o t ih => intro w v; exact ih _ (fixed_step w o v)

theorem fixed_run (l : List (Op H)) : Inv ((World.zero : World H).run l) := run_inv l _ fixed_init

theorem fixed_disjoint (r s a : Nat) : InBlock r a → InBlock s a → r = s := by
  unfold InBlock base BLOCK
  intro p q
  omega

theorem fixed_partition (w : World H) (v : Inv w) (r : Nat) (h1 : 1 ≤ r) (_ : r ≤ ROWS) :
    (w.used r = false ∧ ∀ h, w.row h ≠ r) ∨
    (w.used r = true ∧ ∃ h, w.row h = r ∧ ∀ g, w.row g = r → g = h) := by
  cases u : w.used r with
  | false =>
    refine Or.inl ⟨rfl, fun h q => ?_⟩
    have := v.row_used h (by omega)
    rw [q, u] at this
    exact Bool.noConfusion this
  | true =>
    obtain ⟨h, hh⟩ := v.used_held r u
    exact Or.inr ⟨rfl, h, hh, fun g hg => v.row_inj g h (by omega) (by omega)⟩

theorem in_block (r i : Nat) (h1 : 1 ≤ r) (h2 : r ≤ ROWS) (l : i < BLOCK) :
    InBlock r (base r + i) ∧ base r + i < SIZE := by
  unfold InBlock base BLOCK ROWS SIZE at *
  omega

theorem size_pos (w : World H) (h : H) (l : 0 < w.size h) : w.row h ≠ 0 := by
  intro z
  simp [World.size, z] at l

theorem cells_block (w : World H) (v : Table w) (g h : H) (a : Nat) (m : (h, a) ∈ w.cells g) :
    h = g ∧ InBlock (w.row h) a ∧ a < SIZE := by
  simp only [World.cells, List.mem_map, List.mem_range, Prod.mk.injEq] at m
  obtain ⟨i, l, rfl, rfl⟩ := m
  have z := size_pos w g (by omega)
  have r := row_range w v g z
  have s := size_le w v g
  exact ⟨rfl, in_block _ i r.1 r.2 (by omega)⟩

theorem fixed_in_block (w : World H) (v : Inv w) (o : Op H) (h : H) (a : Nat)
    (m : (h, a) ∈ w.reads o ++ w.writes o) :
    InBlock ((w.step o).1.row h) a ∧ a < SIZE := by
  cases o with
  | push g c =>
    simp only [World.reads, World.writes, List.nil_append] at m
    simp only [World.step]
    split at m
    · next l =>
      simp only [l, ite_true]
      split at m
      · simp at m
      · next r e =>
        simp only [List.mem_singleton, Prod.mk.injEq] at m
        obtain ⟨rfl, rfl⟩ := m
        have p := room_some w v.toTable h r e
        simp only [World.hold, put_same]
        exact in_block r _ p.1 p.2.1 l
    · simp at m
  | «at» g i =>
    simp only [World.reads, World.writes, List.append_nil] at m
    simp only [World.step]
    split at m
    · next l =>
      simp only [List.mem_singleton, Prod.mk.injEq] at m
      obtain ⟨rfl, rfl⟩ := m
      have z := size_pos w h (by omega)
      have r := row_range w v.toTable h z
      have s := size_le w v.toTable h
      exact in_block _ _ r.1 r.2 (by omega)
    · simp at m
  | len g => simp [World.reads, World.writes] at m
  | clear g => simp [World.reads, World.writes] at m
  | copy to src =>
    simp only [World.reads, World.writes, List.mem_append] at m
    simp only [World.step]
    by_cases q : w.row to = w.row src
    · simp [q] at m
    · simp only [q, ite_false, false_or] at m ⊢
      by_cases z : w.size src = 0
      · simp [z, World.cells] at m
      · simp only [z, ite_false] at m ⊢
        have ne : src ≠ to := fun k => q (by rw [k])
        have sl := size_le w v.toTable src
        cases e : w.room to with
        | none =>
          simp only [e, List.not_mem_nil, or_false] at m
          have k := cells_block w v.toTable src h a m
          exact k.2
        | some r =>
          simp only [e] at m
          have p := room_some w v.toTable to r e
          rcases m with m | m
          · have k := cells_block w v.toTable src h a m
            obtain ⟨rfl, k⟩ := k
            simp only [World.hold, put_other _ _ _ _ ne]
            exact k
          · simp only [List.mem_map, List.mem_range, Prod.mk.injEq] at m
            obtain ⟨i, l, rfl, rfl⟩ := m
            simp only [World.hold, put_same]
            exact in_block r i p.1 p.2.1 (by omega)
  | eq x y =>
    simp only [World.reads, World.writes, List.append_nil, List.mem_append] at m
    simp only [World.step]
    rcases m with m | m
    · exact (cells_block w v.toTable x h a m).2
    · exact (cells_block w v.toTable y h a m).2
  | swap x y => simp [World.reads, World.writes] at m
  | drop g => simp [World.reads, World.writes] at m

theorem fixed_writes (w : World H) (o : Op H) (a : Nat)
    (n : a ∉ (w.writes o).map Prod.snd) : (w.step o).1.mem a = w.mem a := by
  cases o with
  | push h c =>
    simp only [World.step]
    simp only [World.writes] at n
    split
    · next l =>
      simp only [l, ite_true] at n
      split
      · rfl
      · next r e =>
        simp only [e, List.map_cons, List.map_nil, List.mem_singleton] at n
        simp only [World.hold]
        exact put_other _ _ _ _ n
    · rfl
  | «at» h i => rfl
  | len h => rfl
  | clear h => simp only [World.step, World.clear]; split <;> rfl
  | copy to src =>
    simp only [World.step]
    simp only [World.writes] at n
    split
    · rfl
    · next q =>
      split
      · simp only [World.clear]; split <;> rfl
      · next z =>
        simp only [q, z, or_self, ite_false] at n
        split
        · rfl
        · next r e =>
          simp only [e, List.map_map, List.mem_map, List.mem_range, Function.comp] at n
          simp only [World.hold, blit]
          split
          · next k => exact absurd ⟨a - base r, by omega, by omega⟩ n
          · rfl
  | eq a b => rfl
  | swap a b => rfl
  | drop h => simp only [World.step, World.drop]; split <;> rfl

theorem text_congr (w u : World H) (g h : H) (s : u.size g = w.size h)
    (m : ∀ i, i < w.size h → u.mem (base (u.row g) + i) = w.mem (base (w.row h) + i)) :
    u.text g = w.text h := by
  unfold World.text
  rw [s]
  apply List.map_congr_left
  intro i hi
  exact m i (List.mem_range.mp hi)

theorem fixed_reads (w : World H) (o : Op H) (m : Nat → UInt8)
    (e : ∀ p ∈ w.reads o, m p.2 = w.mem p.2) :
    (({ w with mem := m } : World H).step o).2 = (w.step o).2 ∧
    ∀ a, m a = w.mem a ∨ a ∈ (w.writes o).map Prod.snd →
      (({ w with mem := m } : World H).step o).1.mem a = (w.step o).1.mem a := by
  have tx : ∀ h, (∀ p ∈ w.cells h, m p.2 = w.mem p.2) →
      ({ w with mem := m } : World H).text h = w.text h := by
    intro h k
    apply text_congr
    · rfl
    · intro i l
      exact k (h, base (w.row h) + i) (List.mem_map.mpr ⟨i, List.mem_range.mpr l, rfl⟩)
  cases o with
  | push h c =>
    simp only [World.step, World.writes]
    by_cases l : w.size h < BLOCK
    · have l' : ({ w with mem := m } : World H).size h < BLOCK := l
      rw [ite_eq_left l, ite_eq_left l']
      have rr : ({ w with mem := m } : World H).room h = w.room h := rfl
      rw [rr]
      cases w.room h with
      | none =>
        refine ⟨rfl, fun a k => ?_⟩
        rcases k with k | k
        · exact k
        · simp at k
      | some r =>
        refine ⟨rfl, fun a k => ?_⟩
        simp only [World.hold]
        by_cases q : a = base r + w.size h
        · subst q; rw [put_same]; exact put_same _ _ _
        · rw [put_other _ _ _ _ q]
          refine (put_other _ _ _ _ q).trans ?_
          rcases k with k | k
          · exact k
          · simp [l, q] at k
    · have l' : ¬ ({ w with mem := m } : World H).size h < BLOCK := l
      rw [ite_eq_right l, ite_eq_right l']
      refine ⟨rfl, fun a k => ?_⟩
      rcases k with k | k
      · exact k
      · simp [l] at k
  | «at» h i =>
    refine ⟨?_, fun a k => by simpa [World.writes, World.step] using k⟩
    simp only [World.step]
    simp only [World.reads] at e
    by_cases l : 0 ≤ i ∧ i < w.size h
    · have l' : 0 ≤ i ∧ i < ({ w with mem := m } : World H).size h := l
      rw [ite_eq_left l, ite_eq_left l']
      rw [ite_eq_left l] at e
      have := e _ (List.mem_singleton.mpr rfl)
      simp only at this
      simp only [this]
    · have l' : ¬ (0 ≤ i ∧ i < ({ w with mem := m } : World H).size h) := l
      rw [ite_eq_right l, ite_eq_right l']
  | len h => exact ⟨rfl, fun a k => by simpa [World.writes, World.step] using k⟩
  | clear h =>
    refine ⟨rfl, fun a k => ?_⟩
    have q : m a = w.mem a := by simpa [World.writes] using k
    simp only [World.step, World.clear]
    split <;> exact q
  | copy to src =>
    simp only [World.step, World.writes]
    simp only [World.reads] at e
    by_cases q : w.row to = w.row src
    · simp only [q, ite_true, true_or]
      exact ⟨trivial, fun a k => by simpa using k⟩
    · simp only [q, ite_false, false_or] at e ⊢
      by_cases z : w.size src = 0
      · have z' : ({ w with mem := m } : World H).size src = 0 := z
        rw [ite_eq_left z, ite_eq_left z', ite_eq_left z]
        refine ⟨rfl, fun a k => ?_⟩
        have q : m a = w.mem a := by simpa using k
        simp only [World.clear]
        split <;> exact q
      · have z' : ¬ ({ w with mem := m } : World H).size src = 0 := z
        rw [ite_eq_right z, ite_eq_right z', ite_eq_right z]
        have rr : ({ w with mem := m } : World H).room to = w.room to := rfl
        rw [rr]
        cases w.room to with
        | none => exact ⟨rfl, fun a k => by simpa using k⟩
        | some r =>
          refine ⟨rfl, fun a k => ?_⟩
          have sz : ({ w with mem := m } : World H).size src = w.size src := rfl
          simp only [World.hold, blit, sz]
          split
          · next c =>
            exact e (src, base (w.row src) + (a - base r))
              (List.mem_map.mpr ⟨a - base r, List.mem_range.mpr (by omega), rfl⟩)
          · next c =>
            rcases k with k | k
            · exact k
            · simp only [List.map_map, List.mem_map, List.mem_range, Function.comp] at k
              obtain ⟨i, l, rfl⟩ := k
              exact absurd ⟨by omega, by omega⟩ c
  | eq a b =>
    simp only [World.reads, List.mem_append] at e
    refine ⟨?_, fun x k => by simpa [World.writes, World.step] using k⟩
    simp only [World.step]
    rw [tx a (fun p k => e p (Or.inl k)), tx b (fun p k => e p (Or.inr k))]
  | swap a b => exact ⟨rfl, fun x k => by simpa [World.writes, World.step] using k⟩
  | drop h =>
    refine ⟨rfl, fun a k => ?_⟩
    have q : m a = w.mem a := by simpa [World.writes] using k
    simp only [World.step, World.drop]
    split <;> exact q

theorem frame_hold (w : World H) (v : Inv w) (h g : H) (r n : Nat) (m : Nat → UInt8)
    (e : w.room h = some r) (k : g ≠ h) (s : ∀ a, ¬ InBlock r a → m a = w.mem a) :
    (w.hold h r n m).text g = w.text g := by
  have al := room_alone w v h g r e k
  have sz : (w.hold h r n m).size g = w.size g := by
    simp [World.size, World.hold, put, k, al]
  apply text_congr _ _ _ _ sz
  intro i l
  have z := size_pos w g (by omega)
  have p := row_range w v.toTable g z
  have q := size_le w v.toTable g
  have b := (in_block (w.row g) i p.1 p.2 (by omega)).1
  have : (w.hold h r n m).row g = w.row g := by simp [World.hold, put, k]
  rw [this]
  exact s _ (fun c => al (fixed_disjoint _ _ _ b c))

theorem frame_clear (w : World H) (v : Inv w) (h g : H) (k : g ≠ h) :
    (w.clear h).text g = w.text g := by
  unfold World.clear
  split
  · rfl
  · next z =>
    apply text_congr
    · simp only [World.size]
      split
      · rfl
      · next y => exact put_other _ _ _ _ (fun q => k (v.row_inj g h y q))
    · intro i _; rfl

theorem fixed_frame (w : World H) (v : Inv w) (o : Op H) (g : H) (n : g ∉ o.targets) :
    (w.step o).1.text g = w.text g := by
  cases o with
  | push h c =>
    simp only [Op.targets, List.mem_singleton] at n
    simp only [World.step]
    split
    · next l =>
      split
      · rfl
      · next r e =>
        have p := room_some w v.toTable h r e
        refine frame_hold w v h g r _ _ e n (fun a q => put_other _ _ _ _ fun k => q ?_)
        rw [k]
        exact (in_block r _ p.1 p.2.1 l).1
    · rfl
  | «at» h i => rfl
  | len h => rfl
  | clear h =>
    simp only [Op.targets, List.mem_singleton] at n
    exact frame_clear w v h g n
  | copy to src =>
    simp only [Op.targets, List.mem_singleton] at n
    simp only [World.step]
    split
    · rfl
    · split
      · exact frame_clear w v to g n
      · split
        · rfl
        · next r e =>
          have p := room_some w v.toTable to r e
          have s := size_le w v.toTable src
          refine frame_hold w v to g r _ _ e n (fun a q => ?_)
          simp only [blit]
          split
          · next k =>
            refine absurd ?_ q
            have := (in_block r (a - base r) p.1 p.2.1 (by omega)).1
            rwa [show base r + (a - base r) = a by omega] at this
          · rfl
  | eq a b => rfl
  | swap a b =>
    simp only [Op.targets, List.mem_cons, List.not_mem_nil, or_false, not_or] at n
    have q : (w.step (.swap a b)).1.row g = w.row g := by simp [World.step, put, n.1, n.2]
    apply text_congr
    · simp only [World.size, q]; rfl
    · intro i _; rw [q]; rfl
  | drop h =>
    simp only [Op.targets, List.mem_singleton] at n
    simp only [World.step, World.drop]
    split
    · rfl
    · next z =>
      have q : put w.row h 0 g = w.row g := put_other _ _ _ _ n
      apply text_congr
      · simp only [World.size, q]
        split
        · rfl
        · next y => exact put_other _ _ _ _ (fun q => n (v.row_inj g h y q))
      · intro i _; simp only [q]

theorem text_hold (w : World H) (h : H) (r n : Nat) (m : Nat → UInt8) (p : 1 ≤ r) :
    (w.hold h r n m).text h = (List.range n).map fun i => m (base r + i) := by
  have : r ≠ 0 := by omega
  simp [World.text, World.size, World.hold, put, this]

theorem room_base (w : World H) (h : H) (r : Nat) (e : w.room h = some r) (i : Nat)
    (l : i < w.size h) : w.row h = r := by
  have z := size_pos w h (by omega)
  simp only [World.room, z, ite_false, Option.some.injEq] at e
  exact e

theorem fixed_push_text (w : World H) (v : Inv w) (h : H) (c : UInt8) :
    ((w.step (.push h c)).2 = 1 ∧ (w.step (.push h c)).1.text h = w.text h ++ [c]) ∨
    ((w.step (.push h c)).2 = -1 ∧ (w.step (.push h c)).1 = w) := by
  simp only [World.step]
  split
  · next l =>
    split
    · exact Or.inr ⟨rfl, rfl⟩
    · next r e =>
      have p := room_some w v.toTable h r e
      refine Or.inl ⟨rfl, ?_⟩
      rw [text_hold _ _ _ _ _ p.1, List.range_succ, List.map_append]
      congr 1
      · unfold World.text
        apply List.map_congr_left
        intro i hi
        have hi := List.mem_range.mp hi
        rw [room_base w h r e i hi]
        exact put_other _ _ _ _ (by omega)
      · simp [put]
  · exact Or.inr ⟨rfl, rfl⟩

theorem fixed_drop_text (w : World H) (v : Inv w) (h : H) :
    (w.step (.drop h)).1.text h = [] ∧
    (w.step (.drop h)).1.used (w.row h) = false ∧
    ∀ g, w.row h ≠ 0 → (w.step (.drop h)).1.row g ≠ w.row h := by
  simp only [World.step, World.drop]
  split
  · next z =>
    refine ⟨by simp [World.text, World.size, z], ?_, fun g k => absurd z k⟩
    cases u : w.used (w.row h) with
    | false => rfl
    | true => have := (v.used_range _ u).1; omega
  · next z =>
    refine ⟨by simp [World.text, World.size, put], put_same _ _ _, fun g _ q => ?_⟩
    simp only [put] at q
    split at q
    · exact z q.symm
    · next k => exact k (v.row_inj g h (by omega) q)

theorem clear_text (w : World H) (h : H) : (w.clear h).text h = [] := by
  unfold World.clear
  split
  · next z => simp [World.text, World.size, z]
  · simp [World.text, World.size, put]

theorem fixed_clear_text (w : World H) (h : H) :
    (w.step (.clear h)).1.text h = [] ∧ (w.step (.clear h)).1.row = w.row := by
  refine ⟨clear_text w h, ?_⟩
  simp only [World.step, World.clear]
  split <;> rfl

theorem fixed_copy_text (w : World H) (v : Inv w) (to src : H) :
    ((w.step (.copy to src)).2 = 1 ∧ (w.step (.copy to src)).1.text to = w.text src) ∨
    ((w.step (.copy to src)).2 = -1 ∧ (w.step (.copy to src)).1 = w) := by
  simp only [World.step]
  split
  · next q =>
    refine Or.inl ⟨rfl, text_congr _ _ _ _ (by simp [World.size, q]) (fun i _ => by rw [q])⟩
  · split
    · next z => exact Or.inl ⟨rfl, by rw [clear_text]; simp [World.text, z]⟩
    · split
      · exact Or.inr ⟨rfl, rfl⟩
      · next r e =>
        have p := room_some w v.toTable to r e
        refine Or.inl ⟨rfl, ?_⟩
        rw [text_hold _ _ _ _ _ p.1]
        unfold World.text
        apply List.map_congr_left
        intro i hi
        have hi := List.mem_range.mp hi
        simp only [blit]
        rw [ite_eq_left (by omega), Nat.add_sub_cancel_left]

theorem fixed_swap_text (w : World H) (a b : H) :
    (w.step (.swap a b)).1.text a = w.text b ∧ (w.step (.swap a b)).1.text b = w.text a := by
  constructor
  · by_cases q : a = b
    · subst q; apply text_congr <;> simp [World.step, World.size, put]
    · apply text_congr <;> simp [World.step, World.size, put, q]
  · apply text_congr <;> simp [World.step, World.size, put]

theorem two_holders_false :
    ∃ (w : World Bool) (o : Op Bool) (g : Bool),
      Table w ∧ w.row true = w.row false ∧ g ∉ o.targets ∧ (w.step o).1.text g ≠ w.text g := by
  refine ⟨⟨fun _ => 0, fun r => decide (r = 1), fun _ => 0, fun _ => 1⟩, .push true 7, false,
    ⟨?_, ?_, ?_, ?_, ?_⟩, rfl, ?_, ?_⟩
  · intro h _; rfl
  · intro r z
    simp only [decide_eq_true_eq] at z
    subst z
    unfold ROWS
    omega
  · intro r z
    simp only [decide_eq_true_eq] at z
    exact ⟨true, z.symm⟩
  · intro r; exact Nat.zero_le _
  · intro r _; rfl
  · simp [Op.targets]
  · simp [World.step, World.size, World.room, World.hold, World.text, put, BLOCK]

end RulSem.Arena
