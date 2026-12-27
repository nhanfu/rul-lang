import RulSem.CrossCheckerCostExample

namespace RulSem.CrossChecker.Example

def lowerBlock : Block where
  name := "sum"
  depth := 0
  parameters := ["n#0"]
  clause := ⟨[("n#0", 3)], 4⟩
  parts := [.one, .one, .seq 1 2, .one, .one, .seq 4 5, .iter 6 "k#5" 1 2 bound, .seq 3 7, .one, .seq 8 9]
  body := 10
  shown := 3

def lowerFile : File where
  specs := []
  decls := []
  stores := []
  obligations := [
    ⟨0, [], [(.req, bound)], bound, .r1 [1, 1]⟩,
    ⟨0, [], [(.inv, ⟨[("i#4", -1), ("k#5", 1)], 0⟩), (.guard, ⟨[("i#4", 1), ("n#0", -1)], 0⟩)],
      ⟨[("k#5", 1), ("n#0", -1)], 0⟩, .r1 [1, 1, 1]⟩,
    ⟨0, [], [(.req, bound)], ⟨[], 0⟩, .r1 [0, 1]⟩]
  costs := [.lower lowerBlock]

theorem lower_fits (n m : Nat) : Fits lowerFile (state n m) :=
  ⟨by simp [lowerFile], by simp [lowerFile], by simp [lowerFile], fun _ _ => rfl⟩

theorem lower_entry (n : Nat) : Entry lowerFile lowerBlock (state n 0) := by
  refine ⟨lower_fits n 0, ?_⟩
  intro i hi o ho h hh _
  have hi : i = 3 ∨ i = 1 := by
    simpa [Block.shownAtEntry, lowerBlock, Shape.shownAtEntry] using hi
  rcases hi with rfl | rfl <;>
  · simp only [lowerFile, Nat.reduceSub, List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at ho
    subst ho
    simp only [List.mem_singleton] at hh
    subst hh
    simp [bound, eval, state]

theorem lower_left (n : Nat) : Given lowerFile 2 (state n n) := by
  intro o ho f hf
  simp only [lowerFile, Nat.reduceSub, List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at ho
  subst ho
  simp only [Obligation.given, List.filter_cons, List.filter_nil] at hf
  simp at hf
  rcases hf with rfl | rfl <;> simp [eval, state]

theorem lower_repeats (n k : Nat) : Completes lowerFile lowerBlock (.many 6 k) (state n 0) (k * 3) := by
  induction k with
  | zero => simpa using Completes.none lowerBlock 6 (state n 0)
  | succ k ih =>
    have body : Completes lowerFile lowerBlock (.part 6) (state n 0) (1 + 1) :=
      .seq (a := 4) (b := 5) rfl (.one rfl) (.one rfl)
    have := Completes.more ih body
    rwa [show k * 3 + (1 + 1) + 1 = (k + 1) * 3 by omega] at this

theorem cost_min_reached (n : Nat) : ∃ w, Entry lowerFile lowerBlock w ∧ w.val "n#0" = n ∧
    ∃ t, Completes lowerFile lowerBlock (.part lowerBlock.body) w t ∧
      t = 3 * n + 4 ∧ (t : Int) = eval w.val lowerBlock.clause := by
  refine ⟨state n 0, lower_entry n, rfl, 1 + 1 + (1 + n * 3) + 1, ?_, by omega, ?_⟩
  · refine .seq (a := 8) (b := 9) rfl (.seq (a := 3) (b := 7) rfl (.seq (a := 1) (b := 2) rfl (.one rfl) (.one rfl)) ?_)
      (.one rfl)
    exact .iter (a := 6) (counter := "k#5") (i := 1) (j := 2) (bound := bound) rfl
      ⟨lower_fits n n, by simp [lowerBlock, state], rfl, rfl⟩ (by simp [state]) (lower_left n) (lower_repeats n n)
  · simp only [eval, lowerBlock, state, List.map_cons, List.map_nil, List.sum_cons, List.sum_nil, ite_true]
    push_cast; ring

end RulSem.CrossChecker.Example
