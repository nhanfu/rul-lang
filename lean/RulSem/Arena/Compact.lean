import RulSem.Arena.SegList
import RulSem.Arena.Fixed

namespace RulSem.Arena

open Pool

set_option linter.unusedSectionVars false

variable {H : Type} [DecidableEq H]

theorem compact_segs (l : List Seg) : ∀ (m : Nat → UInt8) (a d : Nat),
    (RulSem.Arena.compact m a d l).2 = l.filter fun s => s.row ≠ 0 := by
  induction l with
  | nil => intros; rfl
  | cons s t ih =>
    intro m a d
    simp only [RulSem.Arena.compact]
    by_cases z : s.row = 0
    · simp [z, ih]
    · simp only [z, ite_false, ih]
      simp [z]

theorem filter_total (l : List Seg) :
    total (l.filter fun s => s.row ≠ 0) + (gaps l).sum = total l := by
  induction l with
  | nil => rfl
  | cons s t ih =>
    by_cases z : s.row = 0
    · simp [z, gaps, total] at ih ⊢; omega
    · simp [z, gaps, total] at ih ⊢; omega

theorem filter_rows (l : List Seg) (g : Nat) (z : g ≠ 0) :
    (g ∈ rows (l.filter fun s => s.row ≠ 0) ↔ g ∈ rows l) ∧
    capOf g (l.filter fun s => s.row ≠ 0) = capOf g l ∧
    off g (l.filter fun s => s.row ≠ 0) ≤ off g l ∧
    (rows (l.filter fun s => s.row ≠ 0)).count g = (rows l).count g := by
  induction l with
  | nil => simp [off]
  | cons s t ih =>
    obtain ⟨i1, i2, i3, i4⟩ := ih
    by_cases y : s.row = 0
    · have a : ¬ g = 0 := z
      have b : ¬ 0 = g := fun q => z q.symm
      rw [List.filter_cons_of_neg (by simp [y])]
      simp only [rows_cons, List.mem_cons, y, a, false_or, capOf, off, b, ite_false, List.count_cons, beq_iff_eq]
      exact ⟨i1, i2, by omega, by omega⟩
    · rw [List.filter_cons_of_pos (by simp [y])]
      simp only [rows_cons, List.mem_cons, i1, capOf, i2, off, List.count_cons, i4]
      refine ⟨trivial, trivial, ?_, trivial⟩
      split <;> omega

theorem live_bytes (l : List Seg) (r : Nat) (z : r ≠ 0) (p : r ∈ rows l) : ∀ (m : Nat → UInt8) (a : Nat),
    (live m a l).find? (fun x => x.1 = r) = some (r, capOf r l, bytes m (a + off r l) (capOf r l)) := by
  induction l with
  | nil => simp at p
  | cons s t ih =>
    intro m a
    by_cases q : s.row = r
    · have : ¬ s.row = 0 := by omega
      simp [live, q, capOf, off, z]
    · have pt : r ∈ rows t := by
        rcases List.mem_cons.mp p with k | k
        · exact absurd k.symm q
        · exact k
      by_cases y : s.row = 0
      · simp only [live, y, ite_true, capOf, off, show ¬ 0 = r from fun k => z k.symm, ite_false, ih pt m]
        rw [Nat.add_assoc]
      · simp only [live, y, ite_false, capOf, off, q]
        rw [List.find?_cons_of_neg (by simpa using q), ih pt m, Nat.add_assoc]

theorem move_spec (m : Nat → UInt8) (a d n : Nat) (l : d ≤ a) :
    (∀ i, i < n → move m a d n (d + i) = m (a + i)) ∧
    ∀ x, x < d ∨ d + n ≤ x → move m a d n x = m x := by
  induction n with
  | zero => exact ⟨fun i h => absurd h (Nat.not_lt_zero i), fun x _ => rfl⟩
  | succ n ih =>
    constructor
    · intro i h
      simp only [move]
      by_cases k : i = n
      · subst k; rw [put_same]; exact ih.2 _ (Or.inr (by omega))
      · rw [put_other _ _ _ _ (by omega)]; exact ih.1 i (by omega)
    · intro x h
      simp only [move]
      rw [put_other _ _ _ _ (by omega)]
      exact ih.2 x (by omega)

theorem slide_spec (m : Nat → UInt8) (a g n : Nat) (_ : g ≤ a) :
    (∀ i, i < n → slide m a g n (a - g + i) = m (a + i)) ∧
    ∀ x, x < a - g ∨ a - g + n ≤ x → slide m a g n x = m x :=
  move_spec m a (a - g) n (Nat.sub_le a g)

theorem slide_up_false :
    ∃ (m : Nat → UInt8) (a d n i : Nat), a < d ∧ i < n ∧ move m a d n (d + i) ≠ m (a + i) :=
  ⟨fun x => UInt8.ofNat x, 0, 1, 2, 1, by omega, by omega, by simp [move, put]⟩

theorem compact_below (l : List Seg) : ∀ (m : Nat → UInt8) (a d : Nat), d ≤ a →
    ∀ x, x < d → (RulSem.Arena.compact m a d l).1 x = m x := by
  induction l with
  | nil => intros; rfl
  | cons s t ih =>
    intro m a d q x h
    simp only [RulSem.Arena.compact]
    split
    · exact ih m _ d (by omega) x h
    · rw [ih _ _ _ (by omega) x (by omega)]
      exact (slide_spec m a (a - d) s.cap (by omega)).2 x (Or.inl (by omega))

theorem live_same (l : List Seg) : ∀ (m k : Nat → UInt8) (a : Nat), (∀ x, a ≤ x → m x = k x) →
    live m a l = live k a l := by
  induction l with
  | nil => intros; rfl
  | cons s t ih =>
    intro m k a h
    simp only [live]
    have b : bytes m a s.cap = bytes k a s.cap :=
      List.map_congr_left fun i _ => h _ (by omega)
    rw [ih m k _ (fun x q => h x (by omega)), b]

theorem compact_read (l : List Seg) : ∀ (m : Nat → UInt8) (a d : Nat), d ≤ a →
    live (RulSem.Arena.compact m a d l).1 d (RulSem.Arena.compact m a d l).2 = live m a l := by
  induction l with
  | nil => intros; rfl
  | cons s t ih =>
    intro m a d q
    by_cases z : s.row = 0
    · simp only [RulSem.Arena.compact, live, z, ite_true]
      exact ih m _ d (by omega)
    · simp only [RulSem.Arena.compact, live, z, ite_false]
      have sp := slide_spec m a (a - d) s.cap (by omega)
      have b : bytes (RulSem.Arena.compact (slide m a (a - d) s.cap) (a + s.cap) (d + s.cap) t).1 d s.cap =
          bytes m a s.cap := by
        apply List.map_congr_left
        intro i hi
        have hi := List.mem_range.mp hi
        rw [compact_below t _ _ _ (by omega) _ (by omega)]
        have := sp.1 i hi
        rwa [show a - (a - d) = d by omega] at this
      rw [b, ih _ _ _ (by omega)]
      congr 1
      exact live_same t _ _ _ (fun x h => sp.2 x (Or.inr (by omega)))

theorem compact_row (w : Pool H) (r : Nat) (z : r ≠ 0) :
    capOf r w.compact.segs = capOf r w.segs ∧
    ∀ i, i < capOf r w.segs → w.compact.mem (off r w.compact.segs + i) = w.mem (off r w.segs + i) := by
  have e : w.compact.segs = w.segs.filter fun s => s.row ≠ 0 := compact_segs _ _ _ _
  have f := filter_rows w.segs r z
  rw [← e] at f
  refine ⟨f.2.1, fun i hi => ?_⟩
  have p := capOf_mem r w.segs (by omega)
  have a := live_bytes w.segs r z p w.mem 0
  have b := live_bytes w.compact.segs r z (f.1.mpr p) w.compact.mem 0
  have c : live w.compact.mem 0 w.compact.segs = live w.mem 0 w.segs := compact_read w.segs w.mem 0 0 (by omega)
  rw [c, a, f.2.1] at b
  simp only [Option.some.injEq, Prod.mk.injEq, true_and, Nat.zero_add] at b
  exact (List.map_inj_left.mp b i (List.mem_range.mpr hi)).symm

end RulSem.Arena
