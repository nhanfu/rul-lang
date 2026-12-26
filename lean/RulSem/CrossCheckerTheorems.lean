import RulSem.CrossCheckerSound
import RulSem.CrossCheckerLowerExample

namespace RulSem.CrossChecker.Theorems

theorem world_exists (F : File) (h : declaredTogether F = true) : Meaningful F :=
  Proof.world_exists F h

theorem r1_sound (F : File) (o : Obligation) (cert : List Nat)
    (h : o.rule = .r1 cert) (ok : judgeR1 o cert = true) : Follows F o :=
  Proof.r1_sound F o cert h ok

theorem r2_sound (F : File) (done : Done) (o : Obligation) (i j : Nat) (k : Int) (b : Nat)
    (before : DoneSound F done) (h : o.rule = .r2 i j k b) (ok : judgeR2 F done o i j k b = true) : Follows F o :=
  Proof.r2_sound F done o i j k b before h ok

theorem r12_sound (F : File) (done : Done) (o : Obligation) (i j : Nat) (k : Int) (b : Nat)
    (before : DoneSound F done) (h : o.rule = .r12 i j k b) (ok : judgeR12 F done o i j k b = true) : Follows F o :=
  Proof.r12_sound F done o i j k b before h ok

theorem r3_sound (F : File) (done : Done) (o : Obligation) (x : Name) (b s : Nat)
    (declared : declaredTogether F = true) (before : DoneSound F done)
    (h : o.rule = .r3 x b s) (ok : judgeR3 F done o x b s = true) : Follows F o :=
  Proof.r3_sound F done o x b s declared before h ok

theorem r3_pair_sound (F : File) (done : Done) (o : Obligation) (x : Name) (partner : Lin) (b s pb ps : Nat)
    (declared : declaredTogether F = true) (before : DoneSound F done)
    (h : o.rule = .r3pair x partner b s pb ps) (ok : judgeR3pair F done o x partner b s pb ps = true) : Follows F o :=
  Proof.r3_pair_sound F done o x partner b s pb ps declared before h ok

theorem r4_sound (F : File) (done : Done) (o : Obligation) (x : Name) (bound : Lin) (b : Nat)
    (declared : declaredTogether F = true) (before : DoneSound F done)
    (h : o.rule = .r4 x bound b) (ok : judgeR4 F done o x bound b = true) : Follows F o :=
  Proof.r4_sound F done o x bound b declared before h ok

theorem r5_sound (F : File) (done : Done) (o : Obligation) (split : Lin) (a b : Nat)
    (before : DoneSound F done) (h : o.rule = .r5 split a b) (ok : judgeR5 done o split a b = true) : Follows F o :=
  Proof.r5_sound F done o split a b before h ok

theorem r9_base_sound (F : File) (o : Obligation) (a : Name) (cert : List Nat)
    (h : o.rule = .r9base a cert) (ok : judgeR9base F o a cert = true) : Follows F o :=
  Proof.r9_base_sound F o a cert h ok

theorem r9_equal_sound (F : File) (o : Obligation) (a b : Name) (i j : Int) (cert : List Nat)
    (h : o.rule = .r9equal a b i j cert) (ok : judgeR9equal F o a b i j cert = true) : Follows F o :=
  Proof.r9_equal_sound F o a b i j cert h ok

theorem r9_step_sound (F : File) (o : Obligation) (a b c : Name) (cert : List Nat)
    (h : o.rule = .r9step a b c cert) (ok : judgeR9step F o a b c cert = true) : Follows F o :=
  Proof.r9_step_sound F o a b c cert h ok

theorem r11_sound (F : File) (done : Done) (o : Obligation) (x : Name) (b : Nat) (value : Lin)
    (declared : declaredTogether F = true) (before : DoneSound F done)
    (h : o.rule = .r11 x b value) (ok : judgeR11 F done o x b value = true) : Follows F o :=
  Proof.r11_sound F done o x b value declared before h ok

theorem r13_sound (F : File) (o : Obligation) (k : Int) (root : Lin)
    (h : o.rule = .r13 k root) (ok : judgeR13 F o k root = true) : Follows F o :=
  Proof.r13_sound F o k root h ok

theorem r14_sound (F : File) (o : Obligation) (case direction : Nat) (old new : Name)
    (h : o.rule = .r14 case direction old new) (ok : judgeR14 F o case direction old new = true) : Follows F o :=
  Proof.r14_sound F o case direction old new h ok

theorem r15_sound (F : File) (o : Obligation) (direction : Nat) (sum : Name)
    (h : o.rule = .r15 direction sum) (ok : judgeR15 F o direction sum = true) : Follows F o :=
  Proof.r15_sound F o direction sum h ok

theorem r16_sound (F : File) (o : Obligation) (i j : Int) (cert : List Nat)
    (h : o.rule = .r16 i j cert) (ok : judgeR16 F o i j cert = true) : Follows F o :=
  Proof.r16_sound F o i j cert h ok

theorem cells_sound (F : File) (done : Done) (o : Obligation) (w : World)
    (declared : declaredTogether F = true) (before : DoneSound F done)
    (ok : cellsSupported F done o = true) (fits : Fits F w)
    (others : ∀ h ∈ o.hyps, h.1 ≠ .cell → 0 ≤ eval w.val h.2) : ∀ f ∈ o.facts, 0 ≤ eval w.val f :=
  Proof.cells_sound F done o w declared before ok fits others

theorem file_sound (F G : File) (h : judged F = .accepted G) :
    G = F ∧ Meaningful F ∧ ∀ o ∈ F.obligations, Valid F o :=
  Proof.file_sound F G h

theorem text_sound (data : ByteArray) (F : File) (h : check data = .accepted F) :
    (∃ r, readFile data = .ok r ∧ r.file = F) ∧ Meaningful F ∧ ∀ o ∈ F.obligations, Valid F o :=
  Proof.text_sound data F h

theorem power_is_pow2 (F : File) (w : World) (fits : Fits F w) (name : Name)
    (h : ⟨name, 2, 0, 0, 1, 2⟩ ∈ F.specs) : ∀ k, 0 ≤ k → w.fn name k = RulSem.Math.pow2 k :=
  Proof.power_is_pow2 F w fits name h

theorem r17_min_sound (F : File) (o : Obligation) (left : Bool) (direction : Nat) (m : Name)
    (h : o.rule = .r17min left direction m) (ok : judgeR17min F o left direction m = true) : Follows F o :=
  Proof.r17_min_sound F o left direction m h ok

theorem r17_nonneg_sound (F : File) (o : Obligation) (l : Name)
    (h : o.rule = .r17nonneg l) (ok : judgeR17nonneg F o l = true) : Follows F o :=
  Proof.r17_nonneg_sound F o l h ok

theorem r17_power_sound (F : File) (o : Obligation) (above : Bool) (l p : Name)
    (h : o.rule = .r17power above l p) (ok : judgeR17power F o above l p = true) : Follows F o :=
  Proof.r17_power_sound F o above l p h ok

theorem laws_sound (F : File) (done : Done) (o : Obligation) (w : World) (before : DoneSound F done)
    (ok : lawsSupported done o = true) (fits : Fits F w) (others : ∀ f ∈ o.given, 0 ≤ eval w.val f) :
    ∀ h ∈ o.hyps, h.1 ≠ .cell → 0 ≤ eval w.val h.2 :=
  Proof.laws_sound F done o w before ok fits others

theorem normal_sound (F : File) (f g : Lin) (s t : Table) (p : Poly) (hf : normal F {} f = some (s, p))
    (hg : normal F s g = some (t, p)) : ∀ w, Fits F w → eval w.val f = eval w.val g :=
  Proof.normal_sound F f g s t p hf hg

theorem cost_sound (F G : File) (h : judged F = .accepted G) : ∀ B ∈ F.blocks, ∀ w, Entry F B w →
    ∀ t, Takes F B B.depth (.part B.body) w t → (t : Int) ≤ eval w.val B.clause :=
  Proof.cost_sound F G h

theorem text_cost_sound (data : ByteArray) (F : File) (h : check data = .accepted F) : ∀ B ∈ F.blocks, ∀ w,
    Entry F B w → ∀ t, Takes F B B.depth (.part B.body) w t → (t : Int) ≤ eval w.val B.clause :=
  Proof.text_cost_sound data F h

theorem cost_reached (n : Nat) : ∃ w, Entry Example.sumFile Example.sumBlock w ∧ w.val "n#0" = n ∧
    ∃ t, Takes Example.sumFile Example.sumBlock Example.sumBlock.depth (.part Example.sumBlock.body) w t ∧
      (t : Int) = eval w.val Example.sumBlock.clause :=
  Example.cost_reached n

theorem cost_min_sound (F G : File) (h : judged F = .accepted G) : ∀ B ∈ F.lowers, ∀ w, Entry F B w →
    ∀ t, Completes F B (.part B.body) w t → eval w.val B.clause ≤ (t : Int) :=
  Proof.cost_min_sound F G h

theorem text_cost_min_sound (data : ByteArray) (F : File) (h : check data = .accepted F) : ∀ B ∈ F.lowers, ∀ w,
    Entry F B w → ∀ t, Completes F B (.part B.body) w t → eval w.val B.clause ≤ (t : Int) :=
  Proof.text_cost_min_sound data F h

theorem cost_min_reached (n : Nat) : ∃ w, Entry Example.lowerFile Example.lowerBlock w ∧ w.val "n#0" = n ∧
    ∃ t, Completes Example.lowerFile Example.lowerBlock (.part Example.lowerBlock.body) w t ∧
      t = 3 * n + 4 ∧ (t : Int) = eval w.val Example.lowerBlock.clause :=
  Example.cost_min_reached n

end RulSem.CrossChecker.Theorems
