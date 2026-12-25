import RulSem.Arena.Seg

namespace RulSem.Arena

open Pool

set_option linter.unusedSectionVars false

variable {H : Type} [DecidableEq H]

theorem slide_spec (m : Nat → UInt8) (a g n : Nat) (l : g ≤ a) :
    (∀ i, i < n → slide m a g n (a - g + i) = m (a + i)) ∧
    ∀ x, x < a - g ∨ a - g + n ≤ x → slide m a g n x = m x := by
  sorry

theorem slide_up_false :
    ∃ (m : Nat → UInt8) (a d n i : Nat), a < d ∧ i < n ∧ move m a d n (d + i) ≠ m (a + i) := by
  sorry

theorem compact_below (l : List Seg) : ∀ (m : Nat → UInt8) (a d : Nat), d ≤ a →
    ∀ x, x < d → (compact m a d l).1 x = m x := by
  sorry

theorem compact_read (l : List Seg) : ∀ (m : Nat → UInt8) (a d : Nat), d ≤ a →
    live (compact m a d l).1 d (compact m a d l).2 = live m a l := by
  sorry

theorem compact_text (w : Pool H) (v : SegInv w) (h : H) :
    w.compact.text h = w.text h ∧ w.compact.row h = w.row h := by
  sorry

theorem compact_free (w : Pool H) (v : SegInv w) :
    (∀ s ∈ w.compact.segs, s.row ≠ 0) ∧ SIZE - total w.compact.segs = w.freeBytes ∧
    w.compact.freeBytes = w.freeBytes ∧ w.compact.largestFree = w.freeBytes := by
  sorry

theorem compact_alloc (w : Pool H) (v : SegInv w) (r n : Nat) (p : 0 < n) :
    ((take r (up n) w.compact.segs).isSome ↔ up n ≤ w.freeBytes) ∧
    (up n ≤ w.freeBytes → (newRow w.compact.segs).isSome) := by
  sorry

theorem compact_in_block (w : Pool H) (v : SegInv w) (r i : Nat) (z : r ≠ 0)
    (l : i < capOf r w.segs) :
    capOf r w.compact.segs = capOf r w.segs ∧ off r w.compact.segs ≤ off r w.segs ∧
    off r w.segs + i < SIZE ∧ InRow w.compact.segs r (off r w.compact.segs + i) := by
  sorry

end RulSem.Arena
