import RulSem.Kernel.R2

/-!
## R5, R3, R4, R11: case split, induction, bounded forall, instance

Conventions of this file.

* `unit v` is the hyp `1*v` (`ob::hasunit`).
* A universal obligation (R3, R4) holds on a domain: `0 <= v` for R3, `0 <= v < HI` for R4. The
  kernel reads its VAR as a bound variable, so `Holds D dom o` is the claim.
* `hVF`: the declarations `D` stay true when the value of `v` changes. The kernel tests this for the
  terms of the hyps and the goal (`ob::dep`) and not for every declaration, so it is an assumption
  of the theorem (the `mono` lines that do not occur in the obligation are not read by it).
* `exact`: the hyps of the step of R3 (of the body of R4) are only those the rule needs. The kernel
  checks that the needed hyps are there, not that no other hyp is there, and a step with an extra
  hyp proves nothing for the case where the hyp fails. `r3_extra_hyp_counterexample` and
  `counterexamples/r3_extra_step_hyp.oblig` (accepted by the kernel) show it.
-/
namespace RulSem.K

open RulSem.R13

def unit (v : Name) : Lin := { terms := [(1, v)], const := 0 }

theorem coeff_cons (t : Int × Name) (ts : List (Int × Name)) (n : Name) :
    coeff (t :: ts) n = (if t.2 = n then t.1 else 0) + coeff ts n := by simp [coeff]

theorem sumTerms_update (ρ : Val) (v : Name) (k : Int) (ts : List (Int × Name)) :
    sumTerms (Function.update ρ v k) ts = sumTerms ρ ts + coeff ts v * (k - ρ v) := by
  induction ts with
  | nil => simp [sumTerms, coeff]
  | cons t ts ih =>
    rw [sumTerms_cons, sumTerms_cons, ih, coeff_cons]
    by_cases h : t.2 = v
    · simp only [h, Function.update_self, if_true]; ring
    · simp only [h, Function.update_of_ne h, if_false]; ring

theorem sumTerms_update_irrel (ρ : Val) (v : Name) (k : Int) (ts : List (Int × Name))
    (h : ∀ t ∈ ts, t.2 ≠ v) : sumTerms (Function.update ρ v k) ts = sumTerms ρ ts := by
  induction ts with
  | nil => rfl
  | cons t ts ih =>
    rw [sumTerms_cons, sumTerms_cons, ih (fun u hu => h u (List.mem_cons_of_mem _ hu)),
      Function.update_of_ne (h t List.mem_cons_self)]

theorem Sat_update {ρ : Val} {v : Name} {k : Int} {hs : List Lin}
    (h : ∀ f ∈ hs, ∀ t ∈ f.terms, t.2 ≠ v) (hs' : Sat ρ hs) : Sat (Function.update ρ v k) hs := by
  intro f hf
  have := hs' f hf
  simp only [Lin.eval, sumTerms_update_irrel ρ v k f.terms (h f hf)]
  exact this

/-! ### R5: case split on the atom `c` -/

/-- `ob::r5`. `cs1` and `cs2` are the hyps tagged `cell` of the two children. -/
def R5Check (o b1 b2 : Ob) (c : Lin) (cs1 cs2 : List Lin) : Prop :=
  b1.goal = o.goal ∧ b2.goal = o.goal ∧
  (∀ h ∈ b1.hyps, h ∈ o.hyps ∨ h = c ∨ h ∈ cs1) ∧
  (∀ h ∈ b2.hyps, h ∈ o.hyps ∨ h ∈ cs2 ∨
    isZero { terms := h.terms ++ c.terms, const := h.const + c.const + 1 } = true)

/-- **Soundness of R5.** `cs1`, `cs2` are what `ob::cells_backed` and R14 or R15 give: a `cell` hyp of a
child follows from the other hyps of that child. -/
theorem r5_sound (D : Val → Prop) (o b1 b2 : Ob) (c : Lin) (cs1 cs2 : List Lin)
    (hc : R5Check o b1 b2 c cs1 cs2)
    (hcell1 : ∀ ρ, D ρ → Sat ρ o.hyps → 0 ≤ c.eval ρ → Sat ρ cs1)
    (hcell2 : ∀ ρ, D ρ → Sat ρ o.hyps → c.eval ρ < 0 → Sat ρ cs2)
    (h1 : Holds D Top b1) (h2 : Holds D Top b2) : Holds D Top o := by
  obtain ⟨g1, g2, hh1, hh2⟩ := hc
  intro ρ hρ _ hs
  by_cases hge : 0 ≤ c.eval ρ
  · have hb : Sat ρ b1.hyps := by
      intro h hh
      rcases hh1 h hh with hm | rfl | hm
      · exact hs h hm
      · exact hge
      · exact hcell1 ρ hρ hs hge h hm
    have := h1 ρ hρ trivial hb
    rwa [g1] at this
  · have hlt : c.eval ρ < 0 := by omega
    have hb : Sat ρ b2.hyps := by
      intro h hh
      rcases hh2 h hh with hm | hm | hz
      · exact hs h hm
      · exact hcell2 ρ hρ hs hlt h hm
      · have := isZero_sound ρ _ hz
        simp only [Lin.eval, sumTerms_append] at this hlt ⊢
        omega
    have := h2 ρ hρ trivial hb
    rwa [g2] at this

/-! ### R3: induction over the naturals -/

def R3Check (o body step : Ob) (v : Name) : Prop :=
  (∀ h ∈ o.hyps, ∀ t ∈ h.terms, t.2 ≠ v) ∧
  isZero { terms := body.goal.terms ++ neg o.goal.terms ++ [(coeff o.goal.terms v, v)],
           const := body.goal.const - o.goal.const } = true ∧
  isZero { terms := step.goal.terms ++ neg o.goal.terms,
           const := step.goal.const - o.goal.const - coeff o.goal.terms v } = true ∧
  (∀ h ∈ body.hyps, h ∈ o.hyps) ∧
  o.goal ∈ step.hyps ∧ unit v ∈ step.hyps ∧ (∀ h ∈ o.hyps, h ∈ step.hyps)

/-- The step has no hyp beyond the ones the rule asks for (not checked by the kernel). -/
def R3Exact (o step : Ob) (v : Name) : Prop :=
  ∀ h ∈ step.hyps, h ∈ o.hyps ∨ h = o.goal ∨ h = unit v

theorem r3_sound (D : Val → Prop) (o body step : Ob) (v : Name)
    (hc : R3Check o body step v) (hex : R3Exact o step v)
    (hVF : ∀ ρ k, D ρ → D (Function.update ρ v k))
    (hb : Holds D Top body) (hst : Holds D Top step) :
    Holds D (fun ρ => 0 ≤ ρ v) o := by
  obtain ⟨hnv, hbz, hsz, hbh, hgs, hus, hos⟩ := hc
  have hbe := isZero_sound (ρ := fun _ => 0) _ hbz
  have key : ∀ n : Nat, ∀ ρ, D ρ → ρ v = n → Sat ρ o.hyps → 0 ≤ o.goal.eval ρ := by
    intro n
    induction n with
    | zero =>
      intro ρ hρ hv hs
      have h0 := hb ρ hρ trivial (fun h hh => hs h (hbh h hh))
      have e := isZero_sound ρ _ hbz
      simp only [Lin.eval, sumTerms_append, sumTerms_neg, sumTerms_cons, sumTerms_nil] at e h0 ⊢
      rw [hv] at e
      simp at e
      omega
    | succ n ih =>
      intro ρ hρ hv hs
      set ρ' := Function.update ρ v (n : Int) with hρ'
      have hD' : D ρ' := hVF ρ n hρ
      have hs' : Sat ρ' o.hyps := Sat_update hnv hs
      have hv' : ρ' v = n := by simp [hρ']
      have hG := ih ρ' hD' hv' hs'
      have hsat : Sat ρ' step.hyps := by
        intro h hh
        rcases hex h hh with hm | rfl | rfl
        · exact hs' h hm
        · exact hG
        · simp [unit, Lin.eval, sumTerms, hv']
      have hg := hst ρ' hD' trivial hsat
      have e := isZero_sound ρ' _ hsz
      simp only [Lin.eval, sumTerms_append, sumTerms_neg] at e hg hG
      have ev := sumTerms_update ρ v (n : Int) o.goal.terms
      simp only [Lin.eval]
      rw [← hρ'] at ev
      rw [hv] at ev
      have : ((n + 1 : Nat) : Int) = n + 1 := by push_cast; ring
      rw [this] at ev
      nlinarith
  intro ρ hρ hv hs
  have := key (ρ v).toNat ρ hρ (by omega) hs
  exact this

/-! ### The gap: the step with an extra hyp -/

def cxG : Lin := { terms := [(-1, 0)], const := 1 }
def cxBody : Ob := ⟨[], { terms := [], const := 1 }⟩
def cxStep : Ob := ⟨[cxG, unit 0, { terms := [(-1, 0)], const := 0 }], { terms := [(-1, 0)], const := 0 }⟩
def cxO : Ob := ⟨[], cxG⟩

/-- Every check of `ob::r3` passes for `1 - v >= 0` with this step, the base and the step hold, and the
claim is false at `v = 2`. The step has the extra hyp `-v >= 0`. -/
theorem r3_extra_hyp_counterexample :
    R3Check cxO cxBody cxStep 0 ∧ Holds (fun _ => True) Top cxBody ∧ Holds (fun _ => True) Top cxStep ∧
    ¬ Holds (fun _ => True) (fun ρ => 0 ≤ ρ 0) cxO := by
  refine ⟨?_, ?_, ?_, ?_⟩
  · refine ⟨by simp [cxO], by decide, by decide, by simp [cxBody, cxO], by simp [cxStep, cxO], by simp [cxStep], by simp [cxStep, cxO]⟩
  · intro ρ _ _ _; simp [cxBody, Lin.eval, sumTerms]
  · intro ρ _ _ hs
    have h1 := hs _ (by simp [cxStep] : (⟨[(-1, 0)], 0⟩ : Lin) ∈ cxStep.hyps)
    simp only [cxStep, Lin.eval, sumTerms_cons, sumTerms_nil] at h1 ⊢
    omega
  · intro h
    have := h (fun _ => 2) trivial (by simp) (by simp [cxO])
    simp [cxO, cxG, Lin.eval, sumTerms] at this

/-! ### R4: bounded forall -/

def upperOK (f hi : Lin) (v : Name) : Prop :=
  f.const = hi.const - 1 ∧ ∀ ρ, sumTerms ρ f.terms = sumTerms ρ hi.terms - ρ v

def R4Check (o body : Ob) (v : Name) (hi : Lin) : Prop :=
  (∀ t ∈ hi.terms, t.2 ≠ v) ∧ (∀ h ∈ o.hyps, ∀ t ∈ h.terms, t.2 ≠ v) ∧
  (∀ h ∈ o.hyps, h ∈ body.hyps) ∧ body.goal = o.goal ∧
  unit v ∈ body.hyps ∧ ∃ f ∈ body.hyps, upperOK f hi v

def R4Exact (o body : Ob) (v : Name) (hi : Lin) : Prop :=
  ∀ h ∈ body.hyps, h ∈ o.hyps ∨ h = unit v ∨ upperOK h hi v

/-- **Soundness of R4** (with the exactness the kernel does not check). -/
theorem r4_sound (D : Val → Prop) (o body : Ob) (v : Name) (hi : Lin)
    (hc : R4Check o body v hi) (hex : R4Exact o body v hi) (hb : Holds D Top body) :
    Holds D (fun ρ => 0 ≤ ρ v ∧ ρ v < hi.eval ρ) o := by
  obtain ⟨_, _, hsub, hg, hu, f, hf, hfu⟩ := hc
  intro ρ hρ ⟨hv0, hv1⟩ hs
  have := hb ρ hρ trivial (by
    intro h hh
    rcases hex h hh with hm | rfl | hup
    · exact hs h hm
    · simp [unit, Lin.eval, sumTerms, hv0]
    · obtain ⟨e1, e2⟩ := hup
      simp only [Lin.eval, e1, e2]
      simp only [Lin.eval] at hv1
      omega)
  rwa [hg] at this

/-- Same gap for R4: `i - 2 >= 0` on `0 <= i < 4` with a body that has the extra hyp `-i - 1 >= 0`
(`counterexamples/r4_extra_body_hyp.oblig`, accepted by the kernel). -/
def cx4Body : Ob := ⟨[unit 0, { terms := [(-1, 0)], const := 3 }, { terms := [(-1, 0)], const := -1 }],
  { terms := [(1, 0)], const := -2 }⟩
def cx4O : Ob := ⟨[], { terms := [(1, 0)], const := -2 }⟩

theorem r4_extra_hyp_counterexample :
    R4Check cx4O cx4Body 0 { terms := [], const := 4 } ∧ Holds (fun _ => True) Top cx4Body ∧
    ¬ Holds (fun _ => True) (fun ρ => 0 ≤ ρ 0 ∧ ρ 0 < (Lin.eval ρ { terms := [], const := 4 })) cx4O := by
  refine ⟨⟨by simp, by simp [cx4O], by simp [cx4O], by simp [cx4Body, cx4O],
    by simp [cx4Body], ⟨{ terms := [(-1, 0)], const := 3 }, by simp [cx4Body], by
      refine ⟨by simp, fun ρ => by simp [sumTerms]⟩⟩⟩, ?_, ?_⟩
  · intro ρ _ _ hs
    have h1 := hs (unit 0) (by simp [cx4Body])
    have h2 := hs { terms := [(-1, 0)], const := -1 } (by simp [cx4Body])
    simp only [unit, Lin.eval, sumTerms_cons, sumTerms_nil] at h1 h2 ⊢
    omega
  · intro h
    have := h (fun _ => 0) trivial ⟨by simp, by simp [Lin.eval, sumTerms]⟩ (by simp [cx4O])
    simp [cx4O, Lin.eval, sumTerms] at this

/-! ### R11: the instance of a universal fact -/

/-- `f` with the term `c * v` replaced by `c * w`: the substitution of `ob::substlin` for a goal that has
no app atom (the app branch of the kernel, which rewrites the argument of an app, is not modelled). -/
def substLin (g : Lin) (v : Name) (w : Lin) : Lin :=
  { terms := g.terms.flatMap fun t => if t.2 = v then scale t.1 w.terms else [t],
    const := g.const + coeff g.terms v * w.const }

theorem sumTerms_substTerms (ρ : Val) (v : Name) (w : Lin) (hw : ∀ t ∈ w.terms, t.2 ≠ v)
    (ts : List (Int × Name)) :
    sumTerms ρ (ts.flatMap fun t => if t.2 = v then scale t.1 w.terms else [t]) =
    sumTerms (Function.update ρ v (w.eval ρ)) ts - coeff ts v * w.const := by
  induction ts with
  | nil => simp [sumTerms, coeff]
  | cons t ts ih =>
    rw [List.flatMap_cons, sumTerms_append, ih, sumTerms_cons, coeff_cons]
    by_cases h : t.2 = v
    · simp only [h, if_true, scale, sumTerms_map_scale, Function.update_self, Lin.eval]
      ring
    · simp only [h, if_false, sumTerms_cons, sumTerms_nil, Function.update_of_ne h]
      ring

theorem substLin_eval (ρ : Val) (g : Lin) (v : Name) (w : Lin) (hw : ∀ t ∈ w.terms, t.2 ≠ v) :
    (substLin g v w).eval ρ = g.eval (Function.update ρ v (w.eval ρ)) := by
  simp only [substLin, Lin.eval, sumTerms_substTerms ρ v w hw]
  ring

def R11Check (o u : Ob) (v : Name) (w : Lin) : Prop :=
  w ∈ o.hyps ∧ (∀ h ∈ u.hyps, h ∈ o.hyps) ∧ (∀ t ∈ w.terms, t.2 ≠ v) ∧
  isZero { terms := o.goal.terms ++ neg (substLin u.goal v w).terms,
           const := o.goal.const - (substLin u.goal v w).const } = true

/-- **Soundness of R11 for an R3 body.** `u` holds for `VAR >= 0`; its hyps have no `v`. -/
theorem r11_r3_sound (D : Val → Prop) (o u : Ob) (v : Name) (w : Lin)
    (hc : R11Check o u v w) (hnv : ∀ h ∈ u.hyps, ∀ t ∈ h.terms, t.2 ≠ v)
    (hVF : ∀ ρ k, D ρ → D (Function.update ρ v k))
    (hu : Holds D (fun ρ => 0 ≤ ρ v) u) : Holds D Top o := by
  obtain ⟨hw, hsub, hwv, hz⟩ := hc
  intro ρ hρ _ hs
  have hk := hs w hw
  have := hu (Function.update ρ v (w.eval ρ)) (hVF ρ _ hρ) (by simpa using hk)
    (Sat_update hnv (fun h hh => hs h (hsub h hh)))
  have e := eval_eq_of_isZero (ρ := ρ) hz
  rw [e, substLin_eval ρ u.goal v w hwv]
  exact this

/-- **Soundness of R11 for an R4 body.** The extra fact `HI - 1 - w >= 0` is a hyp of `o`. -/
theorem r11_r4_sound (D : Val → Prop) (o u : Ob) (v : Name) (w hi up : Lin)
    (hc : R11Check o u v w) (hnv : ∀ h ∈ u.hyps, ∀ t ∈ h.terms, t.2 ≠ v)
    (hhi : ∀ t ∈ hi.terms, t.2 ≠ v) (hup : up ∈ o.hyps)
    (hupe : ∀ ρ, up.eval ρ = hi.eval ρ - 1 - w.eval ρ)
    (hVF : ∀ ρ k, D ρ → D (Function.update ρ v k))
    (hu : Holds D (fun ρ => 0 ≤ ρ v ∧ ρ v < hi.eval ρ) u) : Holds D Top o := by
  obtain ⟨hw, hsub, hwv, hz⟩ := hc
  intro ρ hρ _ hs
  have hk := hs w hw
  have hk2 := hs up hup
  rw [hupe] at hk2
  have hhe : hi.eval (Function.update ρ v (w.eval ρ)) = hi.eval ρ := by
    simp only [Lin.eval, sumTerms_update_irrel ρ v _ hi.terms hhi]
  have := hu (Function.update ρ v (w.eval ρ)) (hVF ρ _ hρ)
    ⟨by simpa using hk, by rw [hhe]; simp; omega⟩
    (Sat_update hnv (fun h hh => hs h (hsub h hh)))
  have e := eval_eq_of_isZero (ρ := ρ) hz
  rw [e, substLin_eval ρ u.goal v w hwv]
  exact this

#print axioms r5_sound
#print axioms r3_sound
#print axioms r4_sound
#print axioms r11_r3_sound
#print axioms r11_r4_sound
#print axioms r3_extra_hyp_counterexample
#print axioms r4_extra_hyp_counterexample

end RulSem.K
