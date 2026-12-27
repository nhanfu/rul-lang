import RulSem.Kernel.R3pair
import RulSem.Kernel.R9

/-!
## R3 pair form and R11 with an app atom that holds VAR in its argument (D-M35, D-P36)

An app atom `s` is the value of a spec function at a linear argument (`app NAME F LIN`). When the argument holds
`VAR`, the value of `s` changes with `VAR`. `ob::subst` (R3 pair) and `ob::substlin` (R11) rewrite such an atom into the
declared app of the same function at the substituted argument (`ob::app_at`). So the valuation that changes `VAR`
must change the value of those atoms too: `reval apps ρ v k` sets `v := k` and recomputes every app atom from its
argument. A name that is not an app atom is only updated at `v`.

A `mono` over an app atom is not modelled and must not be assumed: the value of such a monomial does not follow
`reval`. The assumption `hVF` (the declarations `D` stay true under `reval`) is the place where it would fail.

Assumptions the theorems make that the kernel does not check:

* `hVF`: `D` stays true under `reval` (as for the case without app atoms, see Induct.lean).
* `ArgsPlain`: the argument of an app has no app atom. `ob::subst_arg` refuses such an argument when the argument
  holds `VAR`, but an argument without `VAR` that holds an app atom is not looked at, and that atom could depend on
  `VAR`.
* `appOf apps v = none`: `VAR` is not itself an app atom.
-/
namespace RulSem.K

open RulSem.R13

def reval (apps : List App) (ρ : Val) (v : Name) (k : Int) : Val := fun x =>
  match appOf apps x with
  | some a => a.spec.val (a.arg.eval (Function.update ρ v k))
  | none => Function.update ρ v k x

def ArgsPlain (apps : List App) : Prop :=
  ∀ a ∈ apps, ∀ u ∈ a.arg.terms, appOf apps u.2 = none

def NoDep (apps : List App) (v : Name) (f : Lin) : Prop :=
  ∀ t ∈ f.terms, t.2 ≠ v ∧ ∀ a, appOf apps t.2 = some a → ∀ u ∈ a.arg.terms, u.2 ≠ v

theorem appOf_mem {apps : List App} {n : Name} {a : App} (h : appOf apps n = some a) : a ∈ apps :=
  List.mem_of_find?_eq_some h

theorem sumTerms_congr {ρ σ : Val} (ts : List (Int × Name)) (h : ∀ t ∈ ts, ρ t.2 = σ t.2) :
    sumTerms ρ ts = sumTerms σ ts := by
  induction ts with
  | nil => rfl
  | cons t ts ih =>
    rw [sumTerms_cons, sumTerms_cons, h t List.mem_cons_self,
      ih (fun u hu => h u (List.mem_cons_of_mem _ hu))]

theorem eval_congr {ρ σ : Val} (f : Lin) (h : ∀ t ∈ f.terms, ρ t.2 = σ t.2) : f.eval ρ = f.eval σ := by
  simp only [Lin.eval, sumTerms_congr f.terms h]

theorem reval_none {apps : List App} {ρ : Val} {v : Name} {k : Int} {x : Name}
    (h : appOf apps x = none) : reval apps ρ v k x = Function.update ρ v k x := by
  simp [reval, h]

theorem reval_some {apps : List App} {ρ : Val} {v : Name} {k : Int} {x : Name} {a : App}
    (h : appOf apps x = some a) :
    reval apps ρ v k x = a.spec.val (a.arg.eval (Function.update ρ v k)) := by
  simp [reval, h]

theorem reval_self {apps : List App} {ρ : Val} {v : Name} {k : Int} (hApp : AppHolds ρ apps)
    (hk : ρ v = k) : reval apps ρ v k = ρ := by
  have hup : Function.update ρ v k = ρ := by rw [← hk]; exact Function.update_eq_self v ρ
  funext x
  cases ha : appOf apps x with
  | none => rw [reval_none ha, hup]
  | some a => rw [reval_some ha, hup, appOf_holds hApp ha]

theorem reval_reval {apps : List App} (hp : ArgsPlain apps) (ρ : Val) (v : Name) (n k : Int) :
    reval apps (reval apps ρ v n) v k = reval apps ρ v k := by
  funext x
  cases ha : appOf apps x with
  | none =>
    rw [reval_none ha, reval_none ha]
    by_cases hx : x = v
    · simp [hx]
    · rw [Function.update_of_ne hx, Function.update_of_ne hx, reval_none ha, Function.update_of_ne hx]
  | some a =>
    rw [reval_some ha, reval_some ha]
    congr 1
    apply eval_congr
    intro u hu
    have hn := hp a (appOf_mem ha) u hu
    by_cases hx : u.2 = v
    · simp [hx]
    · rw [Function.update_of_ne hx, Function.update_of_ne hx, reval_none hn, Function.update_of_ne hx]

theorem reval_at_var {apps : List App} {ρ : Val} {v : Name} (k : Int) (hv : appOf apps v = none) :
    reval apps ρ v k v = k := by
  rw [reval_none hv]; simp

theorem reval_nodep {apps : List App} {ρ : Val} {v : Name} (k : Int) (hApp : AppHolds ρ apps)
    {f : Lin} (hf : NoDep apps v f) : f.eval (reval apps ρ v k) = f.eval ρ := by
  apply eval_congr
  intro t ht
  obtain ⟨h1, h2⟩ := hf t ht
  cases ha : appOf apps t.2 with
  | none => rw [reval_none ha, Function.update_of_ne h1]
  | some a =>
    rw [reval_some ha, appOf_holds hApp ha]
    congr 1
    simp only [Lin.eval, sumTerms_update_irrel ρ v k a.arg.terms (h2 a ha)]

theorem Sat_reval {apps : List App} {ρ : Val} {v : Name} (k : Int) (hApp : AppHolds ρ apps)
    {hs : List Lin} (hnd : ∀ x ∈ hs, NoDep apps v x) (h : Sat ρ hs) : Sat (reval apps ρ v k) hs := by
  intro x hx
  rw [reval_nodep k hApp (hnd x hx)]
  exact h x hx

/-- `t` is the image of the name `s` under the substitution `v := w` of `ob::subst`/`ob::substlin`: an app atom whose
argument holds `v` goes to the declared app of the same function at the substituted argument. -/
def AppSub (apps : List App) (v : Name) (w : Lin) (s t : Name) : Prop :=
  (appOf apps s = none ∧ t = s) ∨
  (∃ a, appOf apps s = some a ∧ (∀ u ∈ a.arg.terms, u.2 ≠ v) ∧ t = s) ∨
  (∃ a b, appOf apps s = some a ∧ (∃ u ∈ a.arg.terms, u.2 = v) ∧ appOf apps t = some b ∧
    b.spec = a.spec ∧ sameVal b.arg (substLin a.arg v w))

/-- The form `g` with the name `v` replaced by `w` and each app atom renamed by `tgt`. -/
def substApp (g : Lin) (v : Name) (w : Lin) (tgt : Name → Name) : Lin :=
  { terms := g.terms.flatMap fun t => if t.2 = v then scale t.1 w.terms else [(t.1, tgt t.2)],
    const := g.const + coeff g.terms v * w.const }

theorem appSub_val {apps : List App} {ρ : Val} {v : Name} {w : Lin} (hApp : AppHolds ρ apps)
    {s t : Name} (hs : s ≠ v) (h : AppSub apps v w s t) :
    ρ t = reval apps ρ v (w.eval ρ) s := by
  rcases h with ⟨h1, rfl⟩ | ⟨a, ha, hnv, rfl⟩ | ⟨a, b, ha, _, hb, hspec, hsame⟩
  · rw [reval_none h1, Function.update_of_ne hs]
  · rw [reval_some ha, appOf_holds hApp ha]
    congr 1
    simp only [Lin.eval, sumTerms_update_irrel ρ v _ a.arg.terms hnv]
  · rw [reval_some ha, appOf_holds hApp hb, sameVal_eval hsame, substLin_eval, hspec]

theorem sumTerms_substApp {apps : List App} {ρ : Val} {v : Name} (w : Lin) (tgt : Name → Name)
    (hApp : AppHolds ρ apps) (hv : appOf apps v = none) (ts : List (Int × Name))
    (h : ∀ t ∈ ts, t.2 ≠ v → AppSub apps v w t.2 (tgt t.2)) :
    sumTerms ρ (ts.flatMap fun t => if t.2 = v then scale t.1 w.terms else [(t.1, tgt t.2)]) =
    sumTerms (reval apps ρ v (w.eval ρ)) ts - coeff ts v * w.const := by
  induction ts with
  | nil => simp [sumTerms, coeff]
  | cons t ts ih =>
    rw [List.flatMap_cons, sumTerms_append, ih (fun u hu => h u (List.mem_cons_of_mem _ hu)),
      sumTerms_cons, coeff_cons]
    by_cases hx : t.2 = v
    · have e : reval apps ρ v (w.eval ρ) t.2 = w.eval ρ := by rw [hx]; exact reval_at_var _ hv
      simp only [hx, ite_true, scale, sumTerms_map_scale] at e ⊢
      rw [e]
      simp only [Lin.eval]
      ring
    · have e := appSub_val hApp hx (h t List.mem_cons_self hx)
      simp only [hx, if_false, sumTerms_cons, sumTerms_nil]
      rw [e]
      ring

theorem substApp_eval {apps : List App} {ρ : Val} {v : Name} (w : Lin) (tgt : Name → Name) (g : Lin)
    (hApp : AppHolds ρ apps) (hv : appOf apps v = none)
    (h : ∀ t ∈ g.terms, t.2 ≠ v → AppSub apps v w t.2 (tgt t.2)) :
    (substApp g v w tgt).eval ρ = g.eval (reval apps ρ v (w.eval ρ)) := by
  simp only [substApp, Lin.eval, sumTerms_substApp w tgt hApp hv g.terms h]
  ring

/-! ### R3, pair form, with app atoms -/

def R3pAppCheck (apps : List App) (o b1 s1 b2 s2 : Ob) (h : Lin) (v : Name) (tgt0 tgt1 : Name → Name) : Prop :=
  (∀ x ∈ o.hyps, NoDep apps v x) ∧
  (∀ t ∈ o.goal.terms ++ h.terms, t.2 ≠ v → AppSub apps v zeroL t.2 (tgt0 t.2)) ∧
  (∀ t ∈ o.goal.terms ++ h.terms, t.2 ≠ v → AppSub apps v (succL v) t.2 (tgt1 t.2)) ∧
  sameVal b1.goal (substApp o.goal v zeroL tgt0) ∧ sameVal b2.goal (substApp h v zeroL tgt0) ∧
  sameVal s1.goal (substApp o.goal v (succL v) tgt1) ∧ sameVal s2.goal (substApp h v (succL v) tgt1) ∧
  (∀ x ∈ b1.hyps, x ∈ o.hyps) ∧ (∀ x ∈ b2.hyps, x ∈ o.hyps) ∧
  PairStep o o.goal h v s1 ∧ PairStep o o.goal h v s2

/-- **Soundness of R3 in pair form when the goal and the partner hold app atoms with `VAR` in the argument.** -/
theorem r3p_app_sound (D : Val → Prop) (apps : List App) (o b1 s1 b2 s2 : Ob) (h : Lin) (v : Name)
    (tgt0 tgt1 : Name → Name)
    (hc : R3pAppCheck apps o b1 s1 b2 s2 h v tgt0 tgt1) (hx1 : PairExact o h v s1) (hx2 : PairExact o h v s2)
    (hv : appOf apps v = none) (hp : ArgsPlain apps) (hApp : ∀ ρ, D ρ → AppHolds ρ apps)
    (hVF : ∀ ρ k, D ρ → D (reval apps ρ v k))
    (hb1 : Holds D Top b1) (hb2 : Holds D Top b2) (hs1 : Holds D Top s1) (hs2 : Holds D Top s2) :
    Holds D (fun ρ => 0 ≤ ρ v) o := by
  obtain ⟨hnd, a0, a1, e1, e2, e3, e4, hbh1, hbh2, _, _⟩ := hc
  have a0g : ∀ t ∈ o.goal.terms, t.2 ≠ v → AppSub apps v zeroL t.2 (tgt0 t.2) :=
    fun t ht => a0 t (List.mem_append_left _ ht)
  have a0h : ∀ t ∈ h.terms, t.2 ≠ v → AppSub apps v zeroL t.2 (tgt0 t.2) :=
    fun t ht => a0 t (List.mem_append_right _ ht)
  have a1g : ∀ t ∈ o.goal.terms, t.2 ≠ v → AppSub apps v (succL v) t.2 (tgt1 t.2) :=
    fun t ht => a1 t (List.mem_append_left _ ht)
  have a1h : ∀ t ∈ h.terms, t.2 ≠ v → AppSub apps v (succL v) t.2 (tgt1 t.2) :=
    fun t ht => a1 t (List.mem_append_right _ ht)
  have key : ∀ n : Nat, ∀ ρ, D ρ → ρ v = n → Sat ρ o.hyps →
      0 ≤ o.goal.eval ρ ∧ 0 ≤ h.eval ρ := by
    intro n
    induction n with
    | zero =>
      intro ρ hρ hv0 hs
      have hv0' : ρ v = 0 := by simpa using hv0
      have g1 := hb1 ρ hρ trivial (fun x hx => hs x (hbh1 x hx))
      have g2 := hb2 ρ hρ trivial (fun x hx => hs x (hbh2 x hx))
      have hz : (zeroL).eval ρ = 0 := by simp [zeroL, Lin.eval, sumTerms]
      rw [sameVal_eval e1, substApp_eval _ _ _ (hApp ρ hρ) hv a0g, hz,
        reval_self (hApp ρ hρ) hv0'] at g1
      rw [sameVal_eval e2, substApp_eval _ _ _ (hApp ρ hρ) hv a0h, hz,
        reval_self (hApp ρ hρ) hv0'] at g2
      exact ⟨g1, g2⟩
    | succ n ih =>
      intro ρ hρ hv0 hs
      set ρ' := reval apps ρ v (n : Int) with hρ'
      have hD' : D ρ' := hVF ρ n hρ
      have hs' : Sat ρ' o.hyps := Sat_reval _ (hApp ρ hρ) hnd hs
      have hv' : ρ' v = n := reval_at_var _ hv
      obtain ⟨hG, hH⟩ := ih ρ' hD' hv' hs'
      have mk : ∀ sb : Ob, PairExact o h v sb → Sat ρ' sb.hyps := by
        intro sb hx x hxm
        rcases hx x hxm with hm | rfl | rfl | rfl
        · exact hs' x hm
        · exact hG
        · exact hH
        · simp [unit, Lin.eval, sumTerms, hv']
      have t1 := hs1 ρ' hD' trivial (mk s1 hx1)
      have t2 := hs2 ρ' hD' trivial (mk s2 hx2)
      have hw : (succL v).eval ρ' = ((n + 1 : Nat) : Int) := by
        simp [succL, Lin.eval, sumTerms, hv']; omega
      have hρv : ρ v = ((n + 1 : Nat) : Int) := hv0
      have hr : reval apps ρ' v (((n + 1 : Nat) : Int)) = ρ := by
        rw [hρ', reval_reval hp, reval_self (hApp ρ hρ) hρv]
      rw [sameVal_eval e3, substApp_eval _ _ _ (hApp ρ' hD') hv a1g, hw, hr] at t1
      rw [sameVal_eval e4, substApp_eval _ _ _ (hApp ρ' hD') hv a1h, hw, hr] at t2
      exact ⟨t1, t2⟩
  intro ρ hρ hv1 hs
  exact (key (ρ v).toNat ρ hρ (by omega) hs).1

/-! ### R11 with an app atom that holds VAR -/

def R11AppCheck (apps : List App) (o u : Ob) (v : Name) (w : Lin) (tgt : Name → Name) : Prop :=
  w ∈ o.hyps ∧ (∀ h ∈ u.hyps, h ∈ o.hyps) ∧ (∀ t ∈ w.terms, t.2 ≠ v) ∧
  (∀ t ∈ u.goal.terms, t.2 ≠ v → AppSub apps v w t.2 (tgt t.2)) ∧
  sameVal o.goal (substApp u.goal v w tgt)

/-- **R11 whose body is R3 (single or pair form)**: the hyps of the body have no dependence on `VAR`, which the
kernel checks in `ob::r3` and `ob::r3p` (`hasvar` and `dep`). -/
theorem r11_app_r3_sound (D : Val → Prop) (apps : List App) (o u : Ob) (v : Name) (w : Lin)
    (tgt : Name → Name) (hc : R11AppCheck apps o u v w tgt)
    (hnd : ∀ h ∈ u.hyps, NoDep apps v h)
    (hv : appOf apps v = none) (hApp : ∀ ρ, D ρ → AppHolds ρ apps)
    (hVF : ∀ ρ k, D ρ → D (reval apps ρ v k))
    (hu : Holds D (fun ρ => 0 ≤ ρ v) u) : Holds D Top o := by
  obtain ⟨hw, hsub, _, hsa, hz⟩ := hc
  intro ρ hρ _ hs
  have hk := hs w hw
  have hρ2 := hVF ρ (w.eval ρ) hρ
  have := hu _ hρ2 (by show 0 ≤ reval apps ρ v _ v; rw [reval_at_var _ hv]; exact hk)
    (Sat_reval _ (hApp ρ hρ) hnd (fun h hh => hs h (hsub h hh)))
  rw [sameVal_eval hz, substApp_eval _ _ _ (hApp ρ hρ) hv hsa]
  exact this

/-- **R11 whose body is R4.** Two things the kernel does not check for an R4 body (`ob::r4` tests `hasvar`, not `dep`,
for the hyps and for `HI`): the hyps of the body, and `HI`, have no app atom that holds `VAR`.
`r11_r4_dep_hyp_counterexample` shows the first one cannot be dropped. -/
theorem r11_app_r4_sound (D : Val → Prop) (apps : List App) (o u : Ob) (v : Name) (w hi up : Lin)
    (tgt : Name → Name) (hc : R11AppCheck apps o u v w tgt)
    (hnd : ∀ h ∈ u.hyps, NoDep apps v h) (hhi : NoDep apps v hi) (hup : up ∈ o.hyps)
    (hupe : ∀ ρ, up.eval ρ = hi.eval ρ - 1 - w.eval ρ)
    (hv : appOf apps v = none) (hApp : ∀ ρ, D ρ → AppHolds ρ apps)
    (hVF : ∀ ρ k, D ρ → D (reval apps ρ v k))
    (hu : Holds D (fun ρ => 0 ≤ ρ v ∧ ρ v < hi.eval ρ) u) : Holds D Top o := by
  obtain ⟨hw, hsub, _, hsa, hz⟩ := hc
  intro ρ hρ _ hs
  have hk := hs w hw
  have hk2 := hs up hup
  rw [hupe] at hk2
  have hρ2 := hVF ρ (w.eval ρ) hρ
  have := hu _ hρ2 ⟨by show 0 ≤ reval apps ρ v _ v; rw [reval_at_var _ hv]; exact hk, by
      show reval apps ρ v _ v < _
      rw [reval_at_var _ hv, reval_nodep _ (hApp ρ hρ) hhi]; omega⟩
    (Sat_reval _ (hApp ρ hρ) hnd (fun h hh => hs h (hsub h hh)))
  rw [sameVal_eval hz, substApp_eval _ _ _ (hApp ρ hρ) hv hsa]
  exact this


/-- The declarations `AppHolds` alone satisfy `hVF` (no `mono` over an app atom): the app atoms are recomputed. -/
theorem appHolds_reval {apps : List App} (hp : ArgsPlain apps)
    (hn : ∀ a ∈ apps, ∀ b ∈ apps, a.sym = b.sym → a = b) (ρ : Val) (v : Name) (k : Int) :
    AppHolds (reval apps ρ v k) apps := by
  intro a ha
  have hs : appOf apps a.sym = some a := by
    cases hf : appOf apps a.sym with
    | none =>
      unfold appOf at hf
      rw [List.find?_eq_none] at hf
      exact absurd (by simp) (hf a ha)
    | some b =>
      have hbm := appOf_mem hf
      have hbs : b.sym = a.sym := by
        have := List.find?_some (show apps.find? (·.sym == a.sym) = some b from hf)
        simpa using this
      rw [hn b hbm a ha hbs]
  rw [reval_some hs]
  congr 1
  apply eval_congr
  intro u hu
  have hn' := hp a ha u hu
  rw [reval_none hn']

/-! ### K-4: R11 over an R4 body whose hyp holds an app atom with `VAR`

`ob::r4` tests the hyps of the body with `hasvar` (the name `v`) and not with `dep`, so a hyp `F(v) - 1 >= 0` is
accepted. The R4 claim is true (here `F(v) = 0` for `v < 2`, the hyp is false on the whole domain). The instance
of R11 keeps that hyp as it is (`F(v)` is not rewritten, it is a hyp of `o`), and in `o` the name `v` is free, so
the hyp can hold and the instance goal `-1 >= 0` is false. Every other assumption of `r11_app_r4_sound` holds:
only `hnd` (the hyps of the body have no app atom that holds `VAR`) fails. Not run through the kernel. -/

def cxSpec : Spec := ⟨0, 0, 1, 0, 0⟩
def cxApps : List App := [⟨1, cxSpec, ⟨[(1, 0)], 0⟩⟩]
def cxHF : Lin := ⟨[(1, 1)], -1⟩
def cxW : Lin := ⟨[(1, 2)], 0⟩
def cxHi : Lin := ⟨[], 2⟩
def cxUp : Lin := ⟨[(-1, 2)], 1⟩
def cxU : Ob := ⟨[cxHF], ⟨[], -1⟩⟩
def cxO11 : Ob := ⟨[cxHF, cxW, cxUp], ⟨[], -1⟩⟩

theorem r11_r4_dep_hyp_counterexample :
    R11AppCheck cxApps cxO11 cxU 0 cxW id ∧ cxUp ∈ cxO11.hyps ∧
    (∀ ρ, cxUp.eval ρ = cxHi.eval ρ - 1 - cxW.eval ρ) ∧
    appOf cxApps 0 = none ∧ ArgsPlain cxApps ∧
    Holds (fun ρ => AppHolds ρ cxApps) (fun ρ => 0 ≤ ρ 0 ∧ ρ 0 < cxHi.eval ρ) cxU ∧
    ¬ NoDep cxApps 0 cxHF ∧
    ¬ Holds (fun ρ => AppHolds ρ cxApps) Top cxO11 := by
  have hv : appOf cxApps 0 = none := by decide
  refine ⟨⟨by simp [cxO11], by simp [cxU, cxO11], by simp [cxW], by simp [cxU], by unfold sameVal; decide⟩,
    by simp [cxO11], fun ρ => by simp [cxUp, cxHi, cxW, Lin.eval, sumTerms]; ring, hv, ?_, ?_, ?_, ?_⟩
  · intro a ha u hu
    simp only [cxApps, List.mem_singleton] at ha
    subst ha
    simp only [cxApps] at hu
    simp at hu
    subst hu
    decide
  · intro ρ hρ ⟨h0, h1⟩ hs
    have hf := hs cxHF (by simp [cxU])
    have ha := hρ ⟨1, cxSpec, ⟨[(1, 0)], 0⟩⟩ (by simp [cxApps])
    simp only [cxHF, cxHi, Lin.eval, sumTerms_cons, sumTerms_nil] at hf h1 ha
    have h0' : ρ 0 = 0 ∨ ρ 0 = 1 := by omega
    rcases h0' with h | h <;> simp [h, cxSpec, Spec.val, Spec.nat] at ha <;> try omega
  · intro hnd
    have := (hnd ⟨1, 1⟩ (by simp [cxHF])).2 ⟨1, cxSpec, ⟨[(1, 0)], 0⟩⟩ (by simp [appOf, cxApps]) ⟨1, 0⟩ (by simp)
    exact this rfl
  · intro hh
    let ρ : Val := fun n => if n = 0 then 5 else if n = 1 then 1 else 0
    have := hh ρ (by
      intro a ha
      simp only [cxApps, List.mem_singleton] at ha
      subst ha
      simp [ρ, cxSpec, Spec.val, Spec.nat, Lin.eval, sumTerms]) trivial (by
      intro x hx
      simp only [cxO11, List.mem_cons, List.not_mem_nil, or_false] at hx
      rcases hx with rfl | rfl | rfl <;> simp [ρ, cxHF, cxW, cxUp, Lin.eval, sumTerms])
    simp [cxO11, Lin.eval, sumTerms] at this

#print axioms appHolds_reval
#print axioms r11_r4_dep_hyp_counterexample

#print axioms r3p_app_sound
#print axioms r11_app_r3_sound
#print axioms r11_app_r4_sound

end RulSem.K
