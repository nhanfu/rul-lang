import RulSem.Kernel.R14

/-!
## R3, pair form (D-M35)

`rule R3 VAR B S PB PS` with `pair H`: the goal `G(VAR)` and the partner `H(VAR)` are proved by one
simultaneous induction. This file covers goals and partners without app atoms: for them `ob::subst` is
the substitution `VAR := 0` or `VAR := VAR + 1` of `substLin`. The kernel also rewrites an app atom
whose argument holds `VAR` into the declared app at the substituted argument; that branch needs a
meaning of `D` that changes with `VAR` (the apps do), and it is not formalised.
-/
namespace RulSem.K

open RulSem.R13

def zeroL : Lin := { terms := [], const := 0 }
def succL (v : Name) : Lin := { terms := [(1, v)], const := 1 }

def sameVal (a b : Lin) : Prop :=
  isZero { terms := a.terms ++ neg b.terms, const := a.const - b.const } = true

theorem sameVal_eval {ρ : Val} {a b : Lin} (h : sameVal a b) : a.eval ρ = b.eval ρ :=
  eval_eq_of_isZero h

def PairStep (o : Ob) (g h : Lin) (v : Name) (sb : Ob) : Prop :=
  g ∈ sb.hyps ∧ h ∈ sb.hyps ∧ (∀ x ∈ o.hyps, x ∈ sb.hyps) ∧ unit v ∈ sb.hyps

def R3pCheck (o b1 s1 b2 s2 : Ob) (h : Lin) (v : Name) : Prop :=
  (∀ x ∈ o.hyps, ∀ t ∈ x.terms, t.2 ≠ v) ∧
  sameVal b1.goal (substLin o.goal v zeroL) ∧ sameVal b2.goal (substLin h v zeroL) ∧
  sameVal s1.goal (substLin o.goal v (succL v)) ∧ sameVal s2.goal (substLin h v (succL v)) ∧
  (∀ x ∈ b1.hyps, x ∈ o.hyps) ∧ (∀ x ∈ b2.hyps, x ∈ o.hyps) ∧
  PairStep o o.goal h v s1 ∧ PairStep o o.goal h v s2

def PairExact (o : Ob) (h : Lin) (v : Name) (sb : Ob) : Prop :=
  ∀ x ∈ sb.hyps, x ∈ o.hyps ∨ x = o.goal ∨ x = h ∨ x = unit v

theorem r3p_sound (D : Val → Prop) (o b1 s1 b2 s2 : Ob) (h : Lin) (v : Name)
    (hc : R3pCheck o b1 s1 b2 s2 h v) (hx1 : PairExact o h v s1) (hx2 : PairExact o h v s2)
    (hVF : ∀ ρ k, D ρ → D (Function.update ρ v k))
    (hb1 : Holds D Top b1) (hb2 : Holds D Top b2) (hs1 : Holds D Top s1) (hs2 : Holds D Top s2) :
    Holds D (fun ρ => 0 ≤ ρ v) o := by
  obtain ⟨hnv, e1, e2, e3, e4, hbh1, hbh2, _, _⟩ := hc
  have key : ∀ n : Nat, ∀ ρ, D ρ → ρ v = n → Sat ρ o.hyps →
      0 ≤ o.goal.eval ρ ∧ 0 ≤ h.eval ρ := by
    intro n
    induction n with
    | zero =>
      intro ρ hρ hv hs
      have hv0 : ρ v = 0 := by simpa using hv
      have hup : Function.update ρ v 0 = ρ := by
        funext m
        by_cases hm : m = v
        · subst hm; simp [hv0]
        · simp [hm]
      have g1 := hb1 ρ hρ trivial (fun x hx => hs x (hbh1 x hx))
      have g2 := hb2 ρ hρ trivial (fun x hx => hs x (hbh2 x hx))
      rw [sameVal_eval e1, substLin_eval] at g1
      rw [sameVal_eval e2, substLin_eval] at g2
      simp only [zeroL, Lin.eval, sumTerms_nil, Int.add_zero] at g1 g2
      rw [hup] at g1 g2
      exact ⟨g1, g2⟩
    | succ n ih =>
      intro ρ hρ hv hs
      set ρ' := Function.update ρ v (n : Int) with hρ'
      have hD' : D ρ' := hVF ρ n hρ
      have hs' : Sat ρ' o.hyps := Sat_update hnv hs
      have hv' : ρ' v = n := by simp [hρ']
      obtain ⟨hG, hH⟩ := ih ρ' hD' hv' hs'
      have mk : ∀ sb : Ob, PairExact o h v sb → Sat ρ' sb.hyps := by
        intro sb hx x hxm
        rcases hx x hxm with hm | rfl | rfl | rfl
        · exact hs' x hm
        · exact hG
        · exact hH
        · simp [unit, Lin.eval, sumTerms, hv']
      have hup : Function.update ρ' v ((n : Int) + 1) = ρ := by
        rw [hρ', Function.update_idem]
        have : ((n : Int) + 1) = ρ v := by rw [hv]; push_cast; ring
        rw [this]; exact Function.update_eq_self v ρ
      have t1 := hs1 ρ' hD' trivial (mk s1 hx1)
      have t2 := hs2 ρ' hD' trivial (mk s2 hx2)
      rw [sameVal_eval e3, substLin_eval] at t1
      rw [sameVal_eval e4, substLin_eval] at t2
      have hw : (succL v).eval ρ' = (n : Int) + 1 := by simp [succL, Lin.eval, sumTerms, hv']; omega
      rw [hw, hup] at t1 t2
      exact ⟨t1, t2⟩
  intro ρ hρ hv hs
  exact (key (ρ v).toNat ρ hρ (by omega) hs).1

#print axioms r3p_sound

end RulSem.K
