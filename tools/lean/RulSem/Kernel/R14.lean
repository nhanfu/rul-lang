import RulSem.Kernel.R9

/-!
## R14 and R15: cells of a region and the store (D-P46, D-P49)

`cell NAME REG VER LIN` says `NAME` is `REG[LIN]` in state `VER`. `store REG V W S LIN` says state `W` of
`REG` is state `V` written at the index `S` with the value `LIN` (the index is a name, or a constant).
`rapp NAME REG VER LIN` says `NAME` is `REG[0] + ... + REG[LIN-1]` of state `VER`. The kernel checks the
use of these lines; their meaning is the generator's claim (trust, as `mono`). The meaning is
`CellDecl`: there is one memory `mem` (region, state, index) that every cell, store and rapp line
describes.

R14 gives a frame (`K < S` or `K > S`: the cell does not change) or the write (`K = S`: the cell is the
value). The cases are decided by hyps (the case fact) or, for a constant store index, by the numbers.
`cell_hyp_sound` is the link of `ob::cells_backed`: a hyp tagged `cell` is the goal of an accepted R14
obligation, and the case fact of that R14 is a hyp of the obligation that uses it; the theorem says the
cell hyp then follows from the other hyps.
-/
namespace RulSem.K

open RulSem.R13

abbrev Mem := Name → Nat → Int → Int

structure Cell where
  sym : Name
  reg : Name
  ver : Nat
  idx : Lin

inductive SIdx where
  | var (s : Name)
  | const (c : Int)

structure Store where
  reg : Name
  v : Nat
  w : Nat
  idx : SIdx
  val : Lin

structure RApp where
  sym : Name
  reg : Name
  ver : Nat
  n : Nat

def Store.at (s : Store) (ρ : Val) : Int :=
  match s.idx with
  | .var n => ρ n
  | .const c => c

def CellDecl (cells : List Cell) (stores : List Store) (rapps : List RApp) (ρ : Val) : Prop :=
  ∃ mem : Mem,
    (∀ c ∈ cells, ρ c.sym = mem c.reg c.ver (c.idx.eval ρ)) ∧
    (∀ s ∈ stores, ∀ i, mem s.reg s.w i = if i = s.at ρ then s.val.eval ρ else mem s.reg s.v i) ∧
    (∀ r ∈ rapps, ρ r.sym = ((List.range r.n).map fun (i : Nat) => mem r.reg r.ver (i : Int)).sum)

def caA (ca : Nat) : Int := if ca = 1 ∨ ca = 2 then -1 else 1
def caK (ca : Nat) : Int := if ca ≤ 1 then -1 else 0

/-- `ob::hyp_is`: a hyp is `s - k - 1` (0), `k - s - 1` (1), `k - s` (2) or `s - k` (3). -/
def hypIs (hyps : List Lin) (s : Name) (k : Lin) (ca : Nat) : Prop :=
  ∃ h ∈ hyps, isZero { terms := h.terms ++ [(-caA ca, s)] ++ scale (caA ca) k.terms,
                       const := h.const + caA ca * k.const - caK ca } = true

theorem hypIs_val {ρ : Val} {hyps : List Lin} {s : Name} {k : Lin} {ca : Nat}
    (h : hypIs hyps s k ca) (hs : Sat ρ hyps) :
    (ca = 0 → k.eval ρ < ρ s) ∧ (ca = 1 → ρ s < k.eval ρ) ∧ (ca = 2 → ρ s ≤ k.eval ρ) ∧
    (ca = 3 → k.eval ρ ≤ ρ s) := by
  obtain ⟨x, hx, hz⟩ := h
  have e := isZero_sound ρ _ hz
  have hxn := hs x hx
  simp only [Lin.eval, sumTerms_append, sumTerms_cons, sumTerms_nil, scale, sumTerms_map_scale] at e hxn
  refine ⟨fun hc => ?_, fun hc => ?_, fun hc => ?_, fun hc => ?_⟩ <;> subst hc <;>
    simp [caA, caK] at e <;> simp only [Lin.eval] <;> omega

/-- The case facts of an R14 against the hyps `hyps` (`ob::case_in`, and the test inside `ob::r14`). -/
def CaseOK (st : Store) (k : Lin) (cs : Nat) (hyps : List Lin) : Prop :=
  match st.idx with
  | .const sv => k.terms = [] ∧ ((cs = 0 ∧ k.const < sv) ∨ (cs = 1 ∧ sv < k.const) ∨ (cs = 2 ∧ k.const = sv))
  | .var s => if cs = 2 then hypIs hyps s k 2 ∧ hypIs hyps s k 3 else hypIs hyps s k cs

theorem caseOK_val {ρ : Val} {st : Store} {k : Lin} {cs : Nat} {hyps : List Lin}
    (h : CaseOK st k cs hyps) (hs : Sat ρ hyps) :
    (cs = 0 → k.eval ρ < st.at ρ) ∧ (cs = 1 → st.at ρ < k.eval ρ) ∧ (cs = 2 → k.eval ρ = st.at ρ) := by
  unfold CaseOK at h
  cases hi : st.idx with
  | const sv =>
    rw [hi] at h
    simp only at h
    obtain ⟨ht, h⟩ := h
    have hk : k.eval ρ = k.const := by simp [Lin.eval, ht, sumTerms]
    have hat : st.at ρ = sv := by simp [Store.at, hi]
    rw [hk, hat]
    refine ⟨fun hc => ?_, fun hc => ?_, fun hc => ?_⟩ <;> subst hc <;> omega
  | var s =>
    rw [hi] at h
    simp only at h
    have hat : st.at ρ = ρ s := by simp [Store.at, hi]
    rw [hat]
    by_cases h2 : cs = 2
    · rw [if_pos h2] at h
      have a2 := hypIs_val h.1 hs
      have a3 := hypIs_val h.2 hs
      refine ⟨fun hc => by omega, fun hc => by omega, fun _ => ?_⟩
      have := a2.2.2.1 rfl
      have := a3.2.2.2 rfl
      omega
    · rw [if_neg h2] at h
      have a := hypIs_val h hs
      refine ⟨fun hc => a.1 hc, fun hc => a.2.1 hc, fun hc => by omega⟩

/-- The part of the R14 check that does not read the hyps: two cells of one region and one index form,
the store between their states, and the goal as an exact sum. `dr` is DIR, `cs` is CASE. -/
def R14Struct (cells : List Cell) (stores : List Store) (cb nb : Cell) (st : Store) (cs dr : Nat)
    (goal : Lin) : Prop :=
  cb ∈ cells ∧ nb ∈ cells ∧ nb.reg = cb.reg ∧ nb.idx = cb.idx ∧ st ∈ stores ∧ st.reg = cb.reg ∧
  st.v = cb.ver ∧ st.w = nb.ver ∧ cs ≤ 2 ∧ dr ≤ 1 ∧
  isZero { terms := goal.terms ++ [(-(1 - 2 * (dr : Int)), nb.sym)] ++
             (if cs < 2 then [((1 - 2 * (dr : Int)), cb.sym)] else scale (1 - 2 * (dr : Int)) st.val.terms),
           const := goal.const + (if cs < 2 then 0 else (1 - 2 * (dr : Int)) * st.val.const) } = true

theorem r14_core {cells : List Cell} {stores : List Store} {rapps : List RApp} {cb nb : Cell}
    {st : Store} {cs dr : Nat} {goal : Lin} {hyps : List Lin}
    (hS : R14Struct cells stores cb nb st cs dr goal) (hc : CaseOK st cb.idx cs hyps)
    {ρ : Val} (hD : CellDecl cells stores rapps ρ) (hs : Sat ρ hyps) : 0 ≤ goal.eval ρ := by
  obtain ⟨hcb, hnb, hreg, hidx, hst, hsr, hsv, hsw, hcs, hdr, hz⟩ := hS
  obtain ⟨mem, hcell, hstore, _⟩ := hD
  have e := isZero_sound ρ _ hz
  have hO := hcell cb hcb
  have hN := hcell nb hnb
  have hSt := hstore st hst (cb.idx.eval ρ)
  rw [hreg, hidx] at hN
  rw [hsr, hsv, hsw] at hSt
  obtain ⟨c0, c1, c2⟩ := caseOK_val hc hs
  generalize cb.idx.eval ρ = kv at hO hN hSt c0 c1 c2
  have hd : (dr : Int) = 0 ∨ (dr : Int) = 1 := by omega
  by_cases h2 : cs = 2
  · have hk := c2 h2
    rw [if_pos hk] at hSt
    simp only [if_neg (by omega : ¬ cs < 2), Lin.eval, sumTerms_append, sumTerms_cons, sumTerms_nil,
      scale, sumTerms_map_scale] at e
    simp only [Lin.eval] at hSt ⊢
    rcases hd with hd | hd <;> rw [hd] at e <;> nlinarith
  · have hlt : cs < 2 := by omega
    have hne : kv ≠ st.at ρ := by
      rcases (by omega : cs = 0 ∨ cs = 1) with rfl | rfl
      · have := c0 rfl; omega
      · have := c1 rfl; omega
    rw [if_neg hne] at hSt
    simp only [if_pos hlt, Lin.eval, sumTerms_append, sumTerms_cons, sumTerms_nil] at e
    simp only [Lin.eval]
    rcases hd with hd | hd <;> rw [hd] at e <;> nlinarith

/-- **Soundness of R14.** The obligation holds at every valuation that has a memory for the declarations. -/
theorem r14_sound (cells : List Cell) (stores : List Store) (rapps : List RApp) (o : Ob)
    (cb nb : Cell) (st : Store) (cs dr : Nat) (hS : R14Struct cells stores cb nb st cs dr o.goal)
    (hc : CaseOK st cb.idx cs o.hyps) : Holds (CellDecl cells stores rapps) Top o :=
  fun _ hD _ hs => r14_core hS hc hD hs

/-- The link of `ob::cells_backed` and `ob::case_in`: `r` passed R14 (its structure), the case fact is a hyp
of `o`, and `r.goal` is a hyp of `o` tagged `cell`. Then that hyp follows from the other hyps of `o`. -/
theorem cell_hyp_sound (cells : List Cell) (stores : List Store) (rapps : List RApp) (r o : Ob)
    (cb nb : Cell) (st : Store) (cs dr : Nat) (hS : R14Struct cells stores cb nb st cs dr r.goal)
    (hc : CaseOK st cb.idx cs o.hyps) :
    ∀ ρ, CellDecl cells stores rapps ρ → Sat ρ o.hyps → 0 ≤ r.goal.eval ρ :=
  fun _ hD hs => r14_core hS hc hD hs

/-! ### R15: the sum of the first cells -/

def cellAt (cells : List Cell) (reg : Name) (ver : Nat) (i : Nat) : Option Cell :=
  cells.find? fun c => c.reg == reg && c.ver == ver && c.idx.terms.isEmpty && c.idx.const == (i : Int)

/-- `ob::r15`: the goal is `APP - (REG[0] + ... + REG[n-1])` (DIR 0) or its negative (DIR 1), where each cell
is declared. -/
def R15Check (cells : List Cell) (app : RApp) (dr : Nat) (goal : Lin) : Prop :=
  dr ≤ 1 ∧ ∃ cs : List Cell, (List.range app.n).mapM (cellAt cells app.reg app.ver) = some cs ∧
    isZero { terms := goal.terms ++ [(-(1 - 2 * (dr : Int)), app.sym)] ++
               cs.map (fun c => ((1 - 2 * (dr : Int)), c.sym)), const := goal.const } = true

theorem cellAt_sound {cells : List Cell} {reg : Name} {ver i : Nat} {c : Cell}
    (h : cellAt cells reg ver i = some c) :
    c ∈ cells ∧ c.reg = reg ∧ c.ver = ver ∧ c.idx.eval = fun _ => (i : Int) := by
  unfold cellAt at h
  have hp := List.find?_some h
  simp only [Bool.and_eq_true, beq_iff_eq, List.isEmpty_iff] at hp
  obtain ⟨⟨⟨h1, h2⟩, h3⟩, h4⟩ := hp
  refine ⟨List.mem_of_find?_eq_some h, h1, h2, ?_⟩
  funext ρ
  simp [Lin.eval, h3, h4, sumTerms]

theorem mapM_cellAt {cells : List Cell} {reg : Name} {ver : Nat} :
    ∀ (l : List Nat) (cs : List Cell), l.mapM (cellAt cells reg ver) = some cs →
      List.Forall₂ (fun (i : Nat) (c : Cell) => c ∈ cells ∧ c.reg = reg ∧ c.ver = ver ∧ c.idx.eval = fun _ => (i : Int)) l cs := by
  intro l
  induction l with
  | nil => intro cs h; simp at h; subst h; exact List.Forall₂.nil
  | cons i l ih =>
    intro cs h
    simp only [List.mapM_cons, bind, pure, Option.bind_eq_some_iff, Option.some.injEq] at h
    obtain ⟨c, hc, rest, hr, rfl⟩ := h
    exact List.Forall₂.cons (cellAt_sound hc) (ih rest hr)

theorem sum_cells {cells : List Cell} {reg : Name} {ver : Nat} {rapps : List RApp} {ρ : Val}
    {mem : Mem} (hcell : ∀ c ∈ cells, ρ c.sym = mem c.reg c.ver (c.idx.eval ρ)) :
    ∀ (l : List Nat) (cs : List Cell),
      List.Forall₂ (fun (i : Nat) (c : Cell) => c ∈ cells ∧ c.reg = reg ∧ c.ver = ver ∧ c.idx.eval = fun _ => (i : Int)) l cs →
      sumTerms ρ (cs.map fun c => ((1 : Int), c.sym)) = (l.map fun (i : Nat) => mem reg ver (i : Int)).sum := by
  intro l
  induction l with
  | nil => intro cs h; cases h; simp [sumTerms]
  | cons i l ih =>
    intro cs h
    cases h with
    | cons hc hrest =>
      obtain ⟨hm, hr, hv, he⟩ := hc
      simp only [List.map_cons, sumTerms_cons, List.sum_cons]
      rw [ih _ hrest, hcell _ hm, congrFun he ρ, hr, hv]
      simp

theorem sumTerms_cells (ρ : Val) (c : Int) (cs : List Cell) :
    sumTerms ρ (cs.map fun x => (c, x.sym)) = c * sumTerms ρ (cs.map fun x => ((1 : Int), x.sym)) := by
  induction cs with
  | nil => simp [sumTerms]
  | cons x xs ih => simp only [List.map_cons, sumTerms_cons]; rw [ih]; ring

/-- **Soundness of R15.** -/
theorem r15_sound (cells : List Cell) (stores : List Store) (rapps : List RApp) (o : Ob) (app : RApp)
    (dr : Nat) (happ : app ∈ rapps) (hc : R15Check cells app dr o.goal) :
    Holds (CellDecl cells stores rapps) Top o := by
  obtain ⟨hdr, cs, hcs, hz⟩ := hc
  intro ρ hD _ _
  obtain ⟨mem, hcell, _, hrapp⟩ := hD
  have e := isZero_sound ρ _ hz
  have hsum := sum_cells (rapps := rapps) hcell (List.range app.n) cs (mapM_cellAt _ _ hcs)
  have hA := hrapp app happ
  have hscale := sumTerms_cells ρ (1 - 2 * (dr : Int)) cs
  simp only [Lin.eval, sumTerms_append, sumTerms_cons, sumTerms_nil, hscale] at e ⊢
  rw [hsum] at e
  have hd : (dr : Int) = 0 ∨ (dr : Int) = 1 := by omega
  rcases hd with hd | hd <;> rw [hd] at e <;> nlinarith

#print axioms r14_sound
#print axioms cell_hyp_sound
#print axioms r15_sound

end RulSem.K
