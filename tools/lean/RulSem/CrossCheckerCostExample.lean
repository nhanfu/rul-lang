import RulSem.CrossCheckerCostSound

namespace RulSem.CrossChecker.Example

def bound : Lin := ⟨[("n#0", 1)], 0⟩

def left : Lin := ⟨[("k#5", -1), ("n#0", 1)], -1⟩

def sumBlock : Block where
  name := "sum"
  depth := 0
  parameters := ["n#0"]
  clause := ⟨[("n#0", 3)], 4⟩
  parts := [.one, .one, .seq 1 2, .one, .one, .seq 4 5, .iter 6 "k#5" 1 2 bound, .seq 3 7, .one, .seq 8 9]
  body := 10
  shown := 3

def sumFile : File where
  specs := []
  decls := []
  stores := []
  obligations := [
    ⟨0, [], [(.req, bound)], bound, .r1 [1, 1]⟩,
    ⟨0, [], [(.inv, ⟨[("i#4", 1), ("k#5", -1)], 0⟩), (.guard, ⟨[("i#4", -1), ("n#0", 1)], -1⟩)], left, .r1 [1, 1, 1]⟩,
    ⟨0, [], [(.req, bound)], ⟨[], 0⟩, .r1 [0, 1]⟩]
  costs := [.upper sumBlock]

def state (n m : Nat) : World where
  val x := if x = "n#0" then n else m
  fn _ _ := 0
  mem _ _ _ := 0
  log := RulSem.Math.ilog2

theorem state_fits (n m : Nat) : Fits sumFile (state n m) :=
  ⟨by simp [sumFile], by simp [sumFile], by simp [sumFile], fun _ _ => rfl⟩

theorem state_entry (n : Nat) : Entry sumFile sumBlock (state n 0) := by
  refine ⟨state_fits n 0, ?_⟩
  intro i hi o ho h hh _
  have hi : i = 3 ∨ i = 1 := by
    simpa [Block.shownAtEntry, sumBlock, Shape.shownAtEntry] using hi
  rcases hi with rfl | rfl <;>
  · simp only [sumFile, Nat.reduceSub, List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at ho
    subst ho
    simp only [List.mem_singleton] at hh
    subst hh
    simp [bound, eval, state]

theorem state_step (n m : Nat) (h : m < n) : Given sumFile 2 (state n m) := by
  intro o ho f hf
  simp only [sumFile, Nat.reduceSub, List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at ho
  subst ho
  simp only [Obligation.given, List.filter_cons, List.filter_nil] at hf
  simp at hf
  rcases hf with rfl | rfl <;> simp [eval, state]
  omega

theorem repeats (n k : Nat) : Takes sumFile sumBlock 0 (.many 6 k) (state n 0) (k * 3) := by
  induction k with
  | zero => simpa using Takes.none sumBlock 0 6 (state n 0)
  | succ k ih =>
    have body : Takes sumFile sumBlock 0 (.part 6) (state n 0) (1 + 1) :=
      .seq (a := 4) (b := 5) rfl (.one rfl) (.one rfl)
    have := Takes.more ih body
    rwa [show k * 3 + (1 + 1) + 1 = (k + 1) * 3 by omega] at this

theorem cost_reached (n : Nat) : ∃ w, Entry sumFile sumBlock w ∧ w.val "n#0" = n ∧
    ∃ t, Takes sumFile sumBlock sumBlock.depth (.part sumBlock.body) w t ∧ (t : Int) = eval w.val sumBlock.clause := by
  refine ⟨state n 0, state_entry n, rfl, 1 + 1 + (1 + n * 3) + 1, ?_, ?_⟩
  · refine .seq (a := 8) (b := 9) rfl (.seq (a := 3) (b := 7) rfl (.seq (a := 1) (b := 2) rfl (.one rfl) (.one rfl)) ?_)
      (.one rfl)
    refine .iter (a := 6) (counter := "k#5") (i := 1) (j := 2) (bound := bound) rfl ?_ (repeats n n)
    intro m hm
    exact ⟨state n m, ⟨state_fits n m, by simp [sumBlock, state], rfl, rfl⟩, by simp [state], state_step n m hm⟩
  · simp only [eval, sumBlock, state, List.map_cons, List.map_nil, List.sum_cons, List.sum_nil, ite_true]
    push_cast; ring

end RulSem.CrossChecker.Example
