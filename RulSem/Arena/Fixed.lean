import RulSem.Arena.Model

namespace RulSem.Arena

open World

variable {H : Type} [DecidableEq H]

theorem fixed_init : Inv (World.zero : World H) := sorry

theorem fixed_step (w : World H) (o : Op H) : Inv w → Inv (w.step o).1 := sorry

theorem fixed_run (l : List (Op H)) : Inv ((World.zero : World H).run l) := sorry

theorem fixed_disjoint (r s a : Nat) : InBlock r a → InBlock s a → r = s := sorry

theorem fixed_partition (w : World H) (v : Inv w) (r : Nat) (h1 : 1 ≤ r) (h2 : r ≤ ROWS) :
    (w.used r = false ∧ ∀ h, w.row h ≠ r) ∨
    (w.used r = true ∧ ∃ h, w.row h = r ∧ ∀ g, w.row g = r → g = h) := sorry

theorem fixed_in_block (w : World H) (v : Inv w) (o : Op H) (h : H) (a : Nat)
    (m : (h, a) ∈ w.reads o ++ w.writes o) :
    InBlock ((w.step o).1.row h) a ∧ a < SIZE := sorry

theorem fixed_reads (w : World H) (o : Op H) (m : Nat → UInt8)
    (e : ∀ p ∈ w.reads o, m p.2 = w.mem p.2) :
    (({ w with mem := m } : World H).step o).2 = (w.step o).2 ∧
    ∀ a, m a = w.mem a ∨ a ∈ (w.writes o).map Prod.snd →
      (({ w with mem := m } : World H).step o).1.mem a = (w.step o).1.mem a := sorry

theorem fixed_writes (w : World H) (o : Op H) (a : Nat)
    (n : a ∉ (w.writes o).map Prod.snd) : (w.step o).1.mem a = w.mem a := sorry

theorem fixed_frame (w : World H) (v : Inv w) (o : Op H) (g : H) (n : g ∉ o.targets) :
    (w.step o).1.text g = w.text g := sorry

theorem fixed_push_text (w : World H) (v : Inv w) (h : H) (c : UInt8) :
    ((w.step (.push h c)).2 = 1 ∧ (w.step (.push h c)).1.text h = w.text h ++ [c]) ∨
    ((w.step (.push h c)).2 = -1 ∧ (w.step (.push h c)).1 = w) := sorry

theorem fixed_drop_text (w : World H) (v : Inv w) (h : H) :
    (w.step (.drop h)).1.text h = [] ∧
    (w.step (.drop h)).1.used (w.row h) = false ∧
    ∀ g, w.row h ≠ 0 → (w.step (.drop h)).1.row g ≠ w.row h := sorry

theorem fixed_clear_text (w : World H) (h : H) :
    (w.step (.clear h)).1.text h = [] ∧ (w.step (.clear h)).1.row = w.row := sorry

theorem fixed_copy_text (w : World H) (v : Inv w) (to src : H) :
    ((w.step (.copy to src)).2 = 1 ∧ (w.step (.copy to src)).1.text to = w.text src) ∨
    ((w.step (.copy to src)).2 = -1 ∧ (w.step (.copy to src)).1 = w) := sorry

theorem fixed_swap_text (w : World H) (a b : H) :
    (w.step (.swap a b)).1.text a = w.text b ∧ (w.step (.swap a b)).1.text b = w.text a := sorry

theorem two_holders_false :
    ∃ (w : World Bool) (o : Op Bool) (g : Bool),
      Table w ∧ w.row true = w.row false ∧ g ∉ o.targets ∧ (w.step o).1.text g ≠ w.text g := sorry

end RulSem.Arena
