import RulSem

/-!
# L1: the ensures of a callee after a call (D-P83)

After a call returns, the generator writes hyps tagged `ens`: the ensures of the callee with `result` := the returned value and the
parameters := the arguments. `ensures` are run-time checks that stay in a proved program, so a call that returns has passed them.
The parameters are read in the frame at the return: a parameter the callee assigns no longer holds the argument
(`reassigned_param_counterexample`), so a clause that names one gives no hyp. That an unassigned parameter keeps its value through the
body is checked by the tests and by a syntactic scan of the generator, not proved here.
-/
namespace RulSem.Call

open RulSem

/-- A call that returns passed every check of its ensures, in the frame at the return with `result` bound to the value. -/
theorem invoke_ensures {cal : Call} {fn : Fn} {args : List I64} {s u : State} {v : I64}
    (h : invoke cal fn args s = .ok v u) :
    ∃ (t : State) (frame : List (String × I64)) (w : State), check cal fn.ensures_ { t with locals := ("result", v) :: frame } = .ok () w := by
  unfold invoke at h
  split at h
  · split at h
    · dsimp only at h
      split at h
      · rename_i heq
        cases h
        exact ⟨_, _, _, heq⟩
      · cases h
    · cases h
    · cases h
  · cases h

/-- A list of checks that passes has a first check with a value that is not 0, and the rest passes after it. -/
theorem check_cons {cal : Call} {c : Expr} {rest : List Expr} {s w : State}
    (h : check cal (c :: rest) s = .ok () w) :
    ∃ x t, eval cal c s = .ok x t ∧ x ≠ 0 ∧ check cal rest t = .ok () w := by
  simp only [check, bind, EStateM.bind] at h
  split at h
  · rename_i x t heq
    by_cases hx : x = 0
    · subst hx; cases h
    · refine ⟨x, t, heq, hx, ?_⟩
      have hb : (x == 0) = false := by simpa using hx
      rw [hb] at h
      exact h
  · cases h

/-- `fn step(n) ensures result > n { n = 0 return 1 }` returns 1 for the argument 20: `result > 20` is false. -/
def stepFn : Fn :=
  { params := ["n"]
    ensures_ := [.bin .gt (.var "result") (.var "n")]
    body := [.assign "n" (.lit 0), .ret (.lit 1)] }

theorem reassigned_param_counterexample :
    (match call [stepFn] 0 [20] (State.init []) with | .ok v _ => some v | .error _ _ => none) = some 1 ∧
    ¬ ((1 : I64).toInt > (20 : I64).toInt) := by
  constructor <;> decide

#print axioms invoke_ensures
#print axioms check_cons

end RulSem.Call
