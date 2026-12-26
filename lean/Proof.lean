import Mathlib

abbrev Tab := Fin 8 → Int

def load (t : Tab) (k : Nat) (h : k < 8) : Int := t ⟨k, h⟩

def partialSum (t : Tab) : (n : Nat) → n ≤ 8 → Int
  | 0, _ => 0
  | (i+1), h => partialSum t i (by omega) + t ⟨i, by omega⟩

theorem load_in_range (t : Tab) (k : Nat) (h : k < 8) :
    load t k h = t ⟨k, h⟩ := rfl

theorem fin_index_in_range (x : Fin 8) : x.val < 8 := x.isLt

theorem loop_body_index (i : Nat) (guard : i < 8) : i < 8 := guard

theorem partialSum_zero (t : Tab) : partialSum t 0 (by norm_num) = 0 := rfl

theorem partialSum_succ (t : Tab) (i : Nat) (h : i + 1 ≤ 8) :
    partialSum t (i+1) h = partialSum t i (by omega) + t ⟨i, by omega⟩ := rfl
