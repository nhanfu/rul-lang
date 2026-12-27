import RulSem.Arena.SegModel

namespace RulSem.Arena

def rows (l : List Seg) : List Nat := l.map Seg.row

@[simp] theorem rows_nil : rows [] = [] := rfl
@[simp] theorem rows_cons (s : Seg) (t : List Seg) : rows (s :: t) = s.row :: rows t := rfl
@[simp] theorem rows_append (a b : List Seg) : rows (a ++ b) = rows a ++ rows b := List.map_append ..

theorem total_append (a b : List Seg) : total (a ++ b) = total a + total b := by
  induction a with
  | nil => simp [total]
  | cons s t ih => simp only [List.cons_append, total, ih]; omega

theorem off_append (r : Nat) (a b : List Seg) :
    off r (a ++ b) = if r ∈ rows a then off r a else total a + off r b := by
  induction a with
  | nil => simp [total]
  | cons s t ih =>
    simp only [List.cons_append, off, ih, rows_cons, List.mem_cons, total]
    by_cases q : s.row = r
    · simp [q]
    · have : ¬ r = s.row := fun k => q k.symm
      simp only [q, this, false_or, ite_false]
      split <;> omega

theorem capOf_append (r : Nat) (a b : List Seg) :
    capOf r (a ++ b) = if r ∈ rows a then capOf r a else capOf r b := by
  induction a with
  | nil => simp
  | cons s t ih =>
    simp only [List.cons_append, capOf, ih, rows_cons, List.mem_cons]
    by_cases q : s.row = r
    · simp [q]
    · have : ¬ r = s.row := fun k => q k.symm
      simp only [q, this, false_or, ite_false]

theorem capOf_absent (r : Nat) (l : List Seg) (n : r ∉ rows l) : capOf r l = 0 := by
  induction l with
  | nil => rfl
  | cons s t ih =>
    simp only [rows_cons, List.mem_cons, not_or] at n
    simp only [capOf, ih n.2]
    rw [ite_eq_right (fun k => n.1 k.symm)]

theorem capOf_mem (r : Nat) (l : List Seg) (p : 0 < capOf r l) : r ∈ rows l := by
  by_cases k : r ∈ rows l
  · exact k
  · rw [capOf_absent r l k] at p; omega

theorem row_fits (r : Nat) (l : List Seg) : off r l + capOf r l ≤ total l := by
  induction l with
  | nil => simp [off, capOf, total]
  | cons s t ih => simp only [off, capOf, total]; split <;> omega

theorem rows_apart (r s a : Nat) (l : List Seg) (n : r ≠ s) (p : InRow l r a) (q : InRow l s a) : False := by
  induction l generalizing a with
  | nil => simp only [InRow, off, capOf] at p; omega
  | cons x t ih =>
    simp only [InRow, off, capOf] at p q
    by_cases k : x.row = r <;> by_cases j : x.row = s
    · omega
    · simp only [k, ite_true] at p
      simp only [j, ite_false] at q
      omega
    · simp only [j, ite_true] at q
      simp only [k, ite_false] at p
      omega
    · simp only [k, ite_false] at p
      simp only [j, ite_false] at q
      exact ih (a - x.cap) ⟨by omega, by omega⟩ ⟨by omega, by omega⟩

theorem fill_some (r n : Nat) (l k : List Seg) (e : fill r n l = some k) :
    ∃ a s b, l = a ++ s :: b ∧ s.row = 0 ∧ n ≤ s.cap ∧ k = a ++ ⟨r, s.cap⟩ :: b := by
  induction l generalizing k with
  | nil => simp [fill] at e
  | cons s t ih =>
    simp only [fill] at e
    split at e
    · next q =>
      simp only [Option.some.injEq] at e
      exact ⟨[], s, t, rfl, q.1, q.2, e.symm⟩
    · simp only [Option.map_eq_some_iff] at e
      obtain ⟨j, hj, rfl⟩ := e
      obtain ⟨a, x, b, h1, h2, h3, h4⟩ := ih j hj
      exact ⟨s :: a, x, b, by simp [h1], h2, h3, by simp [h4]⟩

theorem fill_none (r n : Nat) (l : List Seg) (e : fill r n l = none) :
    ∀ s ∈ l, s.row = 0 → s.cap < n := by
  induction l with
  | nil => simp
  | cons s t ih =>
    simp only [fill] at e
    split at e
    · simp at e
    · next q =>
      simp only [Option.map_eq_none_iff] at e
      intro x hx z
      rcases List.mem_cons.mp hx with rfl | hx
      · by_cases c : n ≤ x.cap
        · exact absurd ⟨z, c⟩ q
        · omega
      · exact ih e x hx z

theorem widen_some (r c : Nat) (l k : List Seg) (e : widen r c l = some k) :
    ∃ a s, l = a ++ [s] ∧ s.row = r ∧ k = a ++ [⟨r, c⟩] := by
  induction l generalizing k with
  | nil => simp [widen] at e
  | cons s t ih =>
    cases t with
    | nil =>
      simp only [widen] at e
      split at e
      · next q =>
        simp only [Option.some.injEq] at e
        exact ⟨[], s, rfl, q, e.symm⟩
      · simp at e
    | cons y t =>
      simp only [widen, Option.map_eq_some_iff] at e
      obtain ⟨j, hj, rfl⟩ := e
      obtain ⟨a, x, h1, h2, h3⟩ := ih j hj
      exact ⟨s :: a, x, by simp [h1], h2, by simp [h3]⟩

theorem retire_rows (r g : Nat) (l : List Seg) (z : g ≠ 0) :
    g ∈ rows (retire r l) ↔ g ∈ rows l ∧ g ≠ r := by
  simp only [rows, retire, List.map_map, List.mem_map, Function.comp]
  constructor
  · rintro ⟨s, hs, e⟩
    split at e
    · exact absurd e.symm z
    · next k => exact ⟨⟨s, hs, e⟩, fun q => k (by rw [e, q])⟩
  · rintro ⟨⟨s, hs, e⟩, n⟩
    exact ⟨s, hs, by rw [ite_eq_right (by rw [e]; exact n)]; exact e⟩

theorem retire_total (r : Nat) (l : List Seg) : total (retire r l) = total l := by
  induction l with
  | nil => rfl
  | cons s t ih =>
    simp only [retire, List.map_cons, total]
    have : total (List.map (fun s => if s.row = r then (⟨0, s.cap⟩ : Seg) else s) t) = total t := ih
    rw [this]
    split <;> rfl

theorem retire_other (r g : Nat) (l : List Seg) (z : g ≠ 0) (n : g ≠ r) :
    off g (retire r l) = off g l ∧ capOf g (retire r l) = capOf g l := by
  induction l with
  | nil => exact ⟨rfl, rfl⟩
  | cons s t ih =>
    have e : retire r (s :: t) = (if s.row = r then (⟨0, s.cap⟩ : Seg) else s) :: retire r t := rfl
    rw [e]
    by_cases k : s.row = r
    · have a : ¬ s.row = g := fun q => n (by rw [← q, k])
      have b : ¬ 0 = g := fun q => z q.symm
      simp only [k, ite_true, off, capOf, b, ite_false, ih]
      simp only [show ¬ r = g from fun q => n q.symm, ite_false]
      exact ⟨trivial, trivial⟩
    · simp only [k, ite_false, off, capOf, ih]
      exact ⟨trivial, trivial⟩

theorem retire_count (r g : Nat) (l : List Seg) (z : g ≠ 0) :
    (rows (retire r l)).count g ≤ (rows l).count g := by
  induction l with
  | nil => simp [retire]
  | cons s t ih =>
    have e : retire r (s :: t) = (if s.row = r then (⟨0, s.cap⟩ : Seg) else s) :: retire r t := rfl
    rw [e]
    have b : ¬ 0 = g := fun q => z q.symm
    by_cases k : s.row = r
    · simp only [k, ite_true, rows_cons, List.count_cons, beq_iff_eq, b, ite_false]
      split <;> omega
    · simp only [k, ite_false, rows_cons, List.count_cons]
      split <;> omega

theorem retire_tiled (r : Nat) (l : List Seg) (v : Tiled l) : Tiled (retire r l) := by
  refine ⟨?_, by rw [retire_total]; exact v.fits, ?_, fun g z => Nat.le_trans (retire_count r g l z) (v.once g z)⟩
  · intro s hs
    simp only [retire, List.mem_map] at hs
    obtain ⟨x, hx, rfl⟩ := hs
    split <;> exact v.cap_unit x hx
  · intro s hs
    simp only [retire, List.mem_map] at hs
    obtain ⟨x, hx, rfl⟩ := hs
    split
    · exact Nat.zero_le _
    · exact v.row_le x hx

structure Took (l k : List Seg) (r c : Nat) : Prop where
  tiled : Tiled k
  mem : ∀ g, g ≠ 0 → (g ∈ rows k ↔ g ∈ rows l ∨ g = r)
  same : ∀ g, g ≠ 0 → g ≠ r → g ∈ rows l → off g k = off g l ∧ capOf g k = capOf g l
  cap : c ≤ capOf r k

theorem count_absent (g : Nat) (l : List Nat) (n : g ∉ l) : l.count g = 0 := List.count_eq_zero.mpr n

theorem swap_tiled (a b : List Seg) (s : Seg) (r c : Nat) (v : Tiled (a ++ s :: b))
    (u : UNIT ∣ c ∧ 0 < c) (f : total (a ++ ⟨r, c⟩ :: b) ≤ SIZE) (h : r ≤ LIMIT)
    (o : s.row = r ∨ r ∉ rows (a ++ s :: b)) : Tiled (a ++ ⟨r, c⟩ :: b) := by
  refine ⟨?_, f, ?_, ?_⟩
  · intro x hx
    rcases List.mem_append.mp hx with hx | hx
    · exact v.cap_unit x (List.mem_append.mpr (Or.inl hx))
    · rcases List.mem_cons.mp hx with rfl | hx
      · exact u
      · exact v.cap_unit x (List.mem_append.mpr (Or.inr (List.mem_cons_of_mem _ hx)))
  · intro x hx
    rcases List.mem_append.mp hx with hx | hx
    · exact v.row_le x (List.mem_append.mpr (Or.inl hx))
    · rcases List.mem_cons.mp hx with rfl | hx
      · exact h
      · exact v.row_le x (List.mem_append.mpr (Or.inr (List.mem_cons_of_mem _ hx)))
  · intro g z
    have w : (rows (a ++ s :: b)).count g ≤ 1 := v.once g z
    show (rows (a ++ ⟨r, c⟩ :: b)).count g ≤ 1
    simp only [rows_append, rows_cons, List.count_append, List.count_cons] at w ⊢
    by_cases q : r = g
    · rcases o with o | o
      · rw [o] at w; exact w
      · rw [q] at o
        simp only [rows_append, rows_cons, List.mem_append, List.mem_cons, not_or] at o
        rw [count_absent g _ o.1, count_absent g _ o.2.2]
        split <;> omega
    · have : (r == g) = false := by simpa using q
      rw [this]
      simp only [Bool.false_eq_true, ite_false]
      split at w <;> omega

theorem append_tiled (l : List Seg) (r c : Nat) (v : Tiled l) (u : UNIT ∣ c ∧ 0 < c)
    (f : total l + c ≤ SIZE) (h : r ≤ LIMIT) (n : r ∉ rows l) : Tiled (l ++ [⟨r, c⟩]) := by
  refine ⟨?_, by rw [total_append]; simpa [total] using f, ?_, ?_⟩
  · intro x hx
    rcases List.mem_append.mp hx with hx | hx
    · exact v.cap_unit x hx
    · rw [List.mem_singleton.mp hx]; exact u
  · intro x hx
    rcases List.mem_append.mp hx with hx | hx
    · exact v.row_le x hx
    · rw [List.mem_singleton.mp hx]; exact h
  · intro g z
    have w : (rows l).count g ≤ 1 := v.once g z
    show (rows (l ++ [⟨r, c⟩])).count g ≤ 1
    simp only [rows_append, rows_cons, rows_nil, List.count_append, List.count_cons, List.count_nil]
    by_cases q : r = g
    · rw [q] at n
      rw [count_absent g _ n]
      split <;> omega
    · have : (r == g) = false := by simpa using q
      rw [this]
      simpa using w

theorem take_some (r c : Nat) (l k : List Seg) (e : take r c l = some k) (v : Tiled l)
    (u : UNIT ∣ c ∧ 0 < c) (h : r ≤ LIMIT) (n : r ∉ rows l) : Took l k r c := by
  unfold take at e
  split at e
  · next f =>
    simp only [Option.some.injEq] at e
    subst e
    refine ⟨append_tiled l r c v u f h n, ?_, ?_, ?_⟩
    · intro g _; simp
    · intro g _ _ m
      simp [off_append, capOf_append, m]
    · simp [capOf_append, n, capOf]
  · obtain ⟨a, s, b, rfl, s0, sc, rfl⟩ := fill_some r c l k e
    have uc := v.cap_unit s (by simp)
    refine ⟨swap_tiled a b s r s.cap v uc ?_ h (Or.inr n), ?_, ?_, ?_⟩
    · have := v.fits
      simpa [total_append, total] using this
    · intro g gz
      simp only [rows_append, rows_cons, List.mem_append, List.mem_cons, s0, gz, false_or]
      constructor
      · rintro (q | q | q)
        · exact Or.inl (Or.inl q)
        · exact Or.inr q
        · exact Or.inl (Or.inr q)
      · rintro ((q | q) | q)
        · exact Or.inl q
        · exact Or.inr (Or.inr q)
        · exact Or.inr (Or.inl q)
    · intro g gz gr m
      have a1 : ¬ r = g := fun q => gr q.symm
      have a2 : ¬ 0 = g := fun q => gz q.symm
      simp [off_append, capOf_append, off, capOf, s0, a1, a2]
    · simp only [rows_append, rows_cons, List.mem_append, not_or] at n
      simp [capOf_append, n.1, capOf, sc]

theorem up_unit (n : Nat) (p : 0 < n) : UNIT ∣ up n ∧ 0 < up n ∧ n ≤ up n := by
  unfold up UNIT
  exact ⟨⟨_, Nat.mul_comm _ _⟩, by omega, by omega⟩

theorem stretch_some (r c : Nat) (l k : List Seg) (e : stretch r c l = some k) (v : Tiled l)
    (u : UNIT ∣ c ∧ 0 < c) (z : r ≠ 0) :
    Tiled k ∧ rows k = rows l ∧ off r k = off r l ∧ capOf r k = c ∧
      ∀ g, g ≠ r → g ∈ rows l → off g k = off g l ∧ capOf g k = capOf g l := by
  unfold stretch at e
  split at e
  · next f =>
    obtain ⟨a, s, rfl, sr, rfl⟩ := widen_some r c l k e
    have na : r ∉ rows a := by
      intro q
      have w : (rows (a ++ [s])).count r ≤ 1 := v.once r z
      have := List.count_pos_iff.mpr q
      simp [sr] at w
      omega
    have o1 : off r (a ++ [s]) = total a := by simp [off_append, na, off, sr]
    have hl : r ≤ LIMIT := by have := v.row_le s (by simp); omega
    refine ⟨swap_tiled a [] s r c v u ?_ hl (Or.inl sr), by simp [sr], ?_, ?_, ?_⟩
    · rw [o1] at f
      simpa [total_append, total] using f
    · simp [off_append, na, off, sr]
    · simp [capOf_append, na, capOf]
    · intro g gr m
      have : g ∈ rows a := by
        simp only [rows_append, rows_cons, rows_nil, List.mem_append, List.mem_singleton, sr] at m
        rcases m with m | m
        · exact m
        · exact absurd m gr
      simp [off_append, capOf_append, this]
  · simp at e

theorem newRow_some (l : List Seg) (r : Nat) (e : newRow l = some r) :
    r ∉ rows l ∧ r ≠ 0 ∧ r ≤ LIMIT := by
  unfold newRow at e
  have a := List.find?_some e
  have b := List.mem_of_find?_eq_some e
  simp only [List.mem_map, List.mem_range] at b
  obtain ⟨x, hx, rfl⟩ := b
  refine ⟨?_, by omega, by omega⟩
  simpa [rows] using a

end RulSem.Arena
