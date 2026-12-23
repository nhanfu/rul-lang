import RulSem.Kernel.R1
import RulSem.Kernel.R10

/-!
## R16: linear arithmetic with the product of two hyps (D-D16 of rux-data-types-plan.md)

`rule R16 I J C1 .. CK` is R1 with one more atom, the product of the hyps `I` and `J`, expanded over the declared
monomials (`ob::xprod`) and not tightened. Its coefficient is the last one, after the one of the negated goal. Both hyps are
`>= 0`, so their product is too, and the weighted sum is a contradiction as in R1.

`r16_index`: `i < n`, `1 <= size` and `n * size <= len` give `i * size < len`.
`r16_goal_as_hyp`: when `I` may be the goal, a false goal is accepted. `ob::r1` checks `1 <= I, J <= hyps`.
`r16_fits`: with the bound of `ob::xprod` on a partial product the sum of one name stays in i64.
-/
namespace RulSem.K

open RulSem.R13

def r16 (ms : List Mono) (hyps : List Lin) (goal : Lin) (i j : Nat) (cs : List Nat) (cp : Nat) : Bool :=
  match hyps[i]?, hyps[j]? with
  | some f, some g =>
    match prodLin ms f g with
    | some p =>
      let as := (hyps ++ [negAtom goal]).map tighten ++ [p]
      let ks := cs ++ [cp]
      decide (cs.length = hyps.length + 1) &&
      decide (konst ks as < 0) &&
      (combine ks as).all fun t => coeff (combine ks as) t.2 == 0
    | none => false
  | _, _ => false

/-- **Soundness of R16.** `D` must give the `mono` lines their meaning (as R12 and R13). -/
theorem r16_sound (ms : List Mono) (hyps : List Lin) (goal : Lin) (i j : Nat) (cs : List Nat) (cp : Nat)
    (h : r16 ms hyps goal i j cs cp = true) (D dom : Val → Prop) (hD : ∀ ρ, D ρ → MonoHolds ρ ms) :
    Holds D dom ⟨hyps, goal⟩ := by
  intro ρ hd _ hs
  unfold r16 at h
  split at h
  · rename_i f g hf hg
    split at h
    · rename_i p hp
      simp only [Bool.and_eq_true, decide_eq_true_eq, List.all_eq_true, beq_iff_eq] at h
      obtain ⟨⟨_, hk⟩, hz⟩ := h
      by_contra hneg
      have hgoal : goal.eval ρ < 0 := by
        have : ¬ 0 ≤ goal.eval ρ := hneg
        omega
      have hprod : 0 ≤ p.eval ρ := by
        rw [prodLin_sound (hD ρ hd) hp]
        exact Int.mul_nonneg (hs f (List.mem_of_getElem? hf)) (hs g (List.mem_of_getElem? hg))
      have hsat : Sat ρ ((hyps ++ [negAtom goal]).map tighten ++ [p]) := by
        intro x hx
        rcases List.mem_append.mp hx with hx | hx
        · refine map_tighten_sat ?_ x hx
          intro y hy
          rcases List.mem_append.mp hy with hy | hy
          · exact hs y hy
          · rw [List.mem_singleton.mp hy]; exact negAtom_sound ρ goal hgoal
        · rw [List.mem_singleton.mp hx]; exact hprod
      have h1 := weighted_nonneg ρ (cs ++ [cp]) _ hsat
      rw [weighted_eq, sumTerms_eq_zero ρ _ hz] at h1
      omega
    · exact absurd h (by simp)
  · exact absurd h (by simp)

/-- The use of the rule for a generic index. -/
theorem r16_index (i n size len : Int) (h1 : i < n) (h2 : 1 ≤ size) (h3 : n * size ≤ len) : i * size < len := by
  have h : 0 ≤ (n - 1 - i) * size := Int.mul_nonneg (by omega) (by omega)
  have e : (n - 1 - i) * size = n * size - size - i * size := by ring
  omega

/-- Mutant `r16_goal_as_hyp`: the product with the goal is not a consequence of the hyps. At `x = 2` both hyps hold, the
goal `-1 >= 0` is false, and the kernel without the range check accepts it. -/
theorem r16_goal_as_hyp : ∃ x : Int, 0 ≤ x - 1 ∧ 0 ≤ x - 2 ∧ ¬ 0 ≤ (-1) * (x - 1) := ⟨2, by omega, by omega, by omega⟩

/-- The sum of one name: a partial product of at most `2^28`, a coefficient of at most `2^24`, `16 * 16` products, and at most
`66` tightened atoms with a coefficient and a certificate number of at most `2^24`. -/
theorem r16_fits (a b : Int) (ha : a ≤ 256 * (2 ^ 28 * 2 ^ 24)) (hb : b ≤ 66 * (2 ^ 24 * 2 ^ 24)) : a + b < 2 ^ 63 := by
  norm_num at ha hb ⊢
  omega

#print axioms r16_sound

end RulSem.K
