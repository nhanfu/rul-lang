import RulSem.Arena.SegModel
import RulSem.Arena.Fixed

namespace RulSem.Arena

open Pool

set_option linter.unusedSectionVars false

variable {H : Type} [DecidableEq H]

theorem seg_disjoint (l : List Seg) (i j a : Nat) : InAt l i a → InAt l j a → i = j := by
  sorry

theorem seg_partition (w : Pool H) (v : SegInv w) (a : Nat) (l : a < SIZE) :
    (total w.segs ≤ a ∧ ∀ i, ¬ InAt w.segs i a) ∨
    (a < total w.segs ∧ ∃ i, InAt w.segs i a ∧ ∀ j, InAt w.segs j a → j = i) := by
  sorry

theorem seg_row_unique (w : Pool H) (v : SegInv w) :
    (∀ h, w.row h ≠ 0 → ∃ i, (∃ s : Seg, w.segs[i]? = some s ∧ s.row = w.row h) ∧
      ∀ (j : Nat) (s : Seg), w.segs[j]? = some s → s.row = w.row h → j = i) ∧
    (∀ (i : Nat) (s : Seg), w.segs[i]? = some s → s.row ≠ 0 → ∃ h, w.row h = s.row ∧ ∀ g, w.row g = s.row → g = h) := by
  sorry

theorem seg_init : SegInv (Pool.zero : Pool H) := by
  sorry

theorem seg_step (w : Pool H) (o : SegOp H) : SegInv w → SegInv (w.step o).1 := by
  sorry

theorem seg_run (l : List (SegOp H)) : SegInv ((Pool.zero : Pool H).run l) := by
  sorry

theorem seg_in_block (w : Pool H) (v : SegInv w) (o : Op H) (h : H) (a : Nat) :
    ((h, a) ∈ w.reads o → InRow w.segs (w.row h) a ∧ a < SIZE) ∧
    ((h, a) ∈ w.writes o → InRow (w.stepOn o).1.segs ((w.stepOn o).1.row h) a ∧ a < SIZE) := by
  sorry

theorem seg_writes (w : Pool H) (v : SegInv w) (o : Op H) (a : Nat)
    (n : a ∉ (w.writes o).map Prod.snd) : (w.stepOn o).1.mem a = w.mem a := by
  sorry

theorem seg_frame (w : Pool H) (v : SegInv w) (o : SegOp H) (g : H) (n : g ∉ o.targets) :
    (w.step o).1.text g = w.text g := by
  sorry

theorem seg_push_text (w : Pool H) (v : SegInv w) (h : H) (c : UInt8) :
    ((w.step (.on (.push h c))).2 = 1 ∧ (w.step (.on (.push h c))).1.text h = w.text h ++ [c]) ∨
    ((w.step (.on (.push h c))).2 = -1 ∧ (w.step (.on (.push h c))).1 = w) := by
  sorry

theorem seg_largest (w : Pool H) (v : SegInv w) (r n : Nat) :
    (take r (up n) w.segs).isSome ↔ up n ≤ w.largestFree := by
  sorry

theorem seg_drop_text (w : Pool H) (v : SegInv w) (h : H) :
    (w.step (.on (.drop h))).1.text h = [] ∧
    (∀ g, w.row h ≠ 0 → (w.step (.on (.drop h))).1.row g ≠ w.row h) ∧
    (w.step (.on (.drop h))).1.freeBytes = w.freeBytes + (if w.row h = 0 then 0 else capOf (w.row h) w.segs) := by
  sorry

theorem seg_clear_text (w : Pool H) (h : H) :
    (w.step (.on (.clear h))).1.text h = [] ∧ (w.step (.on (.clear h))).1.row = w.row := by
  sorry

theorem seg_copy_text (w : Pool H) (v : SegInv w) (to src : H) :
    ((w.step (.on (.copy to src))).2 = 1 ∧ (w.step (.on (.copy to src))).1.text to = w.text src) ∨
    ((w.step (.on (.copy to src))).2 = -1 ∧ (w.step (.on (.copy to src))).1 = w) := by
  sorry

theorem seg_swap_text (w : Pool H) (a b : H) :
    (w.step (.on (.swap a b))).1.text a = w.text b ∧ (w.step (.on (.swap a b))).1.text b = w.text a := by
  sorry

end RulSem.Arena
