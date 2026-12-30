import RulSem.Arena.Compact

namespace RulSem.Arena

open Pool

set_option linter.unusedSectionVars false

variable {H : Type} [DecidableEq H]

theorem take_total (l : List Seg) (i : Nat) (s : Seg) (e : l[i]? = some s) :
    total (l.take (i + 1)) = total (l.take i) + s.cap := by
  induction l generalizing i with
  | nil => simp at e
  | cons x t ih =>
    cases i with
    | zero =>
      simp only [List.getElem?_cons_zero, Option.some.injEq] at e
      simp [total, e]
    | succ i =>
      simp only [List.getElem?_cons_succ] at e
      simp only [List.take_succ_cons, total, ih i e]
      omega

theorem take_mono (l : List Seg) (i k : Nat) : total (l.take i) ≤ total (l.take (i + k)) := by
  induction l generalizing i with
  | nil => simp
  | cons x t ih =>
    cases i with
    | zero => simp [total]
    | succ i =>
      rw [show i + 1 + k = (i + k) + 1 by omega]
      simp only [List.take_succ_cons, total]
      have := ih i
      omega

theorem seg_disjoint (l : List Seg) (i j a : Nat) : InAt l i a → InAt l j a → i = j := by
  rintro ⟨s, e, p, q⟩ ⟨x, f, g, h⟩
  have a1 := take_total l i s e
  have a2 := take_total l j x f
  rcases Nat.lt_trichotomy i j with k | k | k
  · have := take_mono l (i + 1) (j - (i + 1))
    rw [show i + 1 + (j - (i + 1)) = j by omega] at this
    omega
  · exact k
  · have := take_mono l (j + 1) (i - (j + 1))
    rw [show j + 1 + (i - (j + 1)) = i by omega] at this
    omega

theorem find_at (l : List Seg) (a : Nat) (h : a < total l) : ∃ i, InAt l i a := by
  induction l generalizing a with
  | nil => simp [total] at h
  | cons s t ih =>
    by_cases k : a < s.cap
    · exact ⟨0, s, rfl, by simp [total], by simpa [total] using k⟩
    · simp only [total] at h
      obtain ⟨i, x, e, p, q⟩ := ih (a - s.cap) (by omega)
      refine ⟨i + 1, x, by simpa using e, ?_, ?_⟩ <;> simp only [List.take_succ_cons, total] <;> omega

theorem at_total (l : List Seg) (i a : Nat) (h : InAt l i a) : a < total l := by
  obtain ⟨s, e, _, q⟩ := h
  have a1 := take_total l i s e
  have a2 := take_mono l (i + 1) l.length
  rw [List.take_of_length_le (by omega : l.length ≤ i + 1 + l.length)] at a2
  omega

theorem seg_partition (w : Pool H) (_ : SegInv w) (a : Nat) (_ : a < SIZE) :
    (total w.segs ≤ a ∧ ∀ i, ¬ InAt w.segs i a) ∨
    (a < total w.segs ∧ ∃ i, InAt w.segs i a ∧ ∀ j, InAt w.segs j a → j = i) := by
  by_cases h : a < total w.segs
  · obtain ⟨i, p⟩ := find_at _ a h
    exact Or.inr ⟨h, i, p, fun j q => seg_disjoint _ _ _ _ q p⟩
  · exact Or.inl ⟨by omega, fun i p => h (at_total _ _ _ p)⟩

theorem once_index (l : List Seg) (r : Nat) (c : (rows l).count r ≤ 1) :
    ∀ (i j : Nat) (s x : Seg), l[i]? = some s → l[j]? = some x → s.row = r → x.row = r → i = j := by
  induction l with
  | nil => intro i j s x e; simp at e
  | cons y t ih =>
    intro i j s x e f p q
    simp only [rows_cons, List.count_cons] at c
    have mem : ∀ (k : Nat) (z : Seg), t[k]? = some z → z.row = r → 0 < (rows t).count r := by
      intro k z h hr
      exact List.count_pos_iff.mpr (List.mem_map.mpr ⟨z, List.mem_of_getElem? h, hr⟩)
    cases i with
    | zero =>
      cases j with
      | zero => rfl
      | succ j =>
        simp only [List.getElem?_cons_zero, Option.some.injEq] at e
        simp only [List.getElem?_cons_succ] at f
        have := mem j x f q
        simp [e, p] at c
        omega
    | succ i =>
      cases j with
      | zero =>
        simp only [List.getElem?_cons_zero, Option.some.injEq] at f
        simp only [List.getElem?_cons_succ] at e
        have := mem i s e p
        simp [f, q] at c
        omega
      | succ j =>
        simp only [List.getElem?_cons_succ] at e f
        exact congrArg (· + 1) (ih (by omega) i j s x e f p q)

theorem seg_row_unique (w : Pool H) (v : SegInv w) :
    (∀ h, w.row h ≠ 0 → ∃ i, (∃ s : Seg, w.segs[i]? = some s ∧ s.row = w.row h) ∧
      ∀ (j : Nat) (s : Seg), w.segs[j]? = some s → s.row = w.row h → j = i) ∧
    (∀ (i : Nat) (s : Seg), w.segs[i]? = some s → s.row ≠ 0 → ∃ h, w.row h = s.row ∧ ∀ g, w.row g = s.row → g = h) := by
  constructor
  · intro h z
    obtain ⟨s, hs, e⟩ := List.mem_map.mp (v.row_seg h z)
    obtain ⟨i, hi⟩ := List.getElem?_of_mem hs
    exact ⟨i, ⟨s, hi, e⟩, fun j x f q => once_index _ _ (v.once _ z) j i x s f hi q e⟩
  · intro i s e z
    obtain ⟨h, hh⟩ := v.seg_held s (List.mem_of_getElem? e) z
    exact ⟨h, hh, fun g hg => v.row_inj g h (by rw [hg]; exact z) (by rw [hg, hh])⟩

theorem seg_init : SegInv (Pool.zero : Pool H) := by
  refine ⟨⟨?_, ?_, ?_, ?_⟩, ?_, ?_, ?_, ?_⟩ <;> simp [Pool.zero, total]

theorem size_row (w : Pool H) (h : H) (l : 0 < w.size h) : w.row h ≠ 0 := by
  intro z
  simp [Pool.size, z] at l

theorem size_cap (w : Pool H) (v : SegInv w) (h : H) : w.size h ≤ capOf (w.row h) w.segs := by
  unfold Pool.size
  split
  · exact Nat.zero_le _
  · next z => exact v.len_le _ z

theorem cap_size (w : Pool H) (v : SegInv w) (h : H) : w.size h ≤ SIZE := by
  have := size_cap w v h
  have := row_fits (w.row h) w.segs
  have := v.fits
  omega

theorem held_row (w : Pool H) (v : SegInv w) (r : Nat) (m : r ∈ rows w.segs) (z : r ≠ 0) :
    ∃ h, w.row h = r := by
  obtain ⟨s, hs, rfl⟩ := List.mem_map.mp m
  exact v.seg_held s hs z

theorem len_dead (w : Pool H) (v : SegInv w) (r : Nat) (n : r ∉ rows w.segs) (z : r ≠ 0) : w.len r = 0 := by
  have := v.len_le r z
  rw [capOf_absent r _ n] at this
  omega

theorem text_same (w u : Pool H) (g h : H) (s : u.size g = w.size h)
    (m : ∀ i, i < w.size h → u.mem (off (u.row g) u.segs + i) = w.mem (off (w.row h) w.segs + i)) :
    u.text g = w.text h := by
  unfold Pool.text bytes
  rw [s]
  apply List.map_congr_left
  intro i hi
  exact m i (List.mem_range.mp hi)

structure Grown (w u : Pool H) (h : H) (need : Nat) : Prop where
  inv : SegInv u
  live : u.row h ≠ 0
  row : ∀ g, g ≠ h → u.row g = w.row g
  len : u.len = w.len
  cap : need ≤ capOf (u.row h) u.segs
  same : ∀ g, g ≠ h → w.row g ≠ 0 →
    off (w.row g) u.segs = off (w.row g) w.segs ∧ capOf (w.row g) u.segs = capOf (w.row g) w.segs
  size : u.size h = w.size h
  out : ∀ a, ¬ InRow u.segs (u.row h) a → u.mem a = w.mem a
  keep : ∀ i, i < w.size h → u.mem (off (u.row h) u.segs + i) = w.mem (off (w.row h) w.segs + i)

theorem inv_same_rows (w : Pool H) (v : SegInv w) (h : H) (k : List Seg)
    (m : Nat → UInt8) (t : Tiled k)
    (r : ∀ g, g ≠ 0 → (g ∈ rows k ↔ g ∈ rows w.segs))
    (c : ∀ g, g ≠ 0 → g ≠ w.row h → g ∈ rows w.segs → capOf g k = capOf g w.segs)
    (l : w.len (w.row h) ≤ capOf (w.row h) k) : SegInv ({ w with mem := m, segs := k } : Pool H) := by
  refine ⟨t, fun g gz => (r _ gz).mpr (v.row_seg g gz), ?_, ?_, v.row_inj⟩
  · intro s hs sz
    exact held_row w v s.row ((r _ sz).mp (List.mem_map.mpr ⟨s, hs, rfl⟩)) sz
  · intro g gz
    by_cases q : g = w.row h
    · rw [q]; exact l
    · by_cases p : g ∈ rows w.segs
      · exact (c g gz q p).symm ▸ v.len_le g gz
      · exact (len_dead w v g p gz).symm ▸ Nat.zero_le _

theorem reserve_grown (w u : Pool H) (v : SegInv w) (h : H) (need : Nat) (p : 0 < need)
    (e : w.reserve h need = some u) : Grown w u h need := by
  have uu := up_unit need p
  unfold Pool.reserve at e
  split at e
  · next z =>
    split at e
    · simp at e
    · next r er =>
      obtain ⟨rn, r0, rl⟩ := newRow_some _ _ er
      split at e
      · simp at e
      · next l el =>
        simp only [Option.some.injEq] at e
        have t := take_some r _ _ _ el v.toTiled ⟨uu.1, uu.2.1⟩ rl rn
        have ne : ∀ g, w.row g ≠ r := by
          intro g q
          exact rn (q ▸ v.row_seg g (by rw [q]; exact r0))
        subst e
        refine ⟨⟨t.tiled, ?_, ?_, ?_, ?_⟩, ?_, ?_, rfl, ?_, ?_, ?_, fun a _ => rfl, ?_⟩
        · intro g gz
          show put w.row h r g ∈ rows l
          by_cases q : g = h
          · subst q; rw [put_same]; exact (t.mem r r0).mpr (Or.inr rfl)
          · have gz : put w.row h r g ≠ 0 := gz
            rw [put_other _ _ _ _ q] at gz ⊢
            exact (t.mem _ gz).mpr (Or.inl (v.row_seg g gz))
        · intro s hs sz
          show ∃ g, put w.row h r g = s.row
          rcases (t.mem _ sz).mp (List.mem_map.mpr ⟨s, hs, rfl⟩) with q | q
          · obtain ⟨g, hg⟩ := held_row w v _ q sz
            refine ⟨g, ?_⟩
            rw [put_other _ _ _ _ (fun k => sz (by rw [← hg, k, z]))]
            exact hg
          · exact ⟨h, by rw [put_same, q]⟩
        · intro g gz
          show w.len g ≤ capOf g l
          by_cases q : g ∈ rows w.segs
          · rw [(t.same g gz (fun k => rn (k ▸ q)) q).2]
            exact v.len_le g gz
          · rw [len_dead w v g q gz]; exact Nat.zero_le _
        · intro a b az ab
          have az : put w.row h r a ≠ 0 := az
          have ab : put w.row h r a = put w.row h r b := ab
          by_cases ha : a = h <;> by_cases hb : b = h
          · rw [ha, hb]
          · rw [ha, put_same, put_other _ _ _ _ hb] at ab
            exact absurd ab.symm (ne b)
          · rw [hb, put_same, put_other _ _ _ _ ha] at ab
            exact absurd ab (ne a)
          · rw [put_other _ _ _ _ ha] at az ab
            rw [put_other _ _ _ _ hb] at ab
            exact v.row_inj a b az ab
        · show put w.row h r h ≠ 0
          rw [put_same]; exact r0
        · intro g q; exact put_other _ _ _ _ q
        · show need ≤ capOf (put w.row h r h) l
          rw [put_same]; exact Nat.le_trans uu.2.2 t.cap
        · intro g _ gz
          exact t.same _ gz (ne g) (v.row_seg g gz)
        · simp only [Pool.size, put_same, r0, ite_false, z, ite_true]
          exact len_dead w v r rn r0
        · intro i hi
          simp [Pool.size, z] at hi
  · next z =>
    have lc := v.len_le _ z
    split at e
    · next c =>
      simp only [Option.some.injEq] at e
      subst e
      exact ⟨v, z, fun g _ => rfl, rfl, c, fun g _ _ => ⟨rfl, rfl⟩, rfl, fun a _ => rfl, fun i _ => rfl⟩
    · next c =>
      have rl : w.row h ≤ LIMIT := by
        obtain ⟨s, hs, q⟩ := List.mem_map.mp (v.row_seg h z)
        rw [← q]; exact v.row_le s hs
      split at e
      · next l el =>
        simp only [Option.some.injEq] at e
        subst e
        obtain ⟨t, tr, tf, tc, ts⟩ := stretch_some _ _ _ _ el v.toTiled ⟨uu.1, uu.2.1⟩ z
        refine ⟨?_, z, fun g _ => rfl, rfl, ?_, ?_, rfl, fun a _ => rfl, ?_⟩
        · refine inv_same_rows w v h l w.mem t (fun g _ => by rw [tr]) (fun g _ q m => (ts g q m).2) ?_
          rw [tc]; omega
        · show need ≤ capOf (w.row h) l
          rw [tc]; exact uu.2.2
        · intro g q gz
          exact ts _ (fun k => q (v.row_inj g h gz k)) (v.row_seg g gz)
        · intro i _
          show w.mem (off (w.row h) l + i) = _
          rw [tf]
      · unfold Pool.renew at e
        split at e
        · simp at e
        · next l el =>
          simp only [Option.some.injEq] at e
          have rt := retire_tiled (w.row h) _ v.toTiled
          have rn : w.row h ∉ rows (retire (w.row h) w.segs) := fun m => ((retire_rows _ _ _ z).mp m).2 rfl
          have cu : UNIT ∣ max (2 * capOf (w.row h) w.segs) (up need) ∧
              0 < max (2 * capOf (w.row h) w.segs) (up need) := by
            obtain ⟨s, hs, q⟩ := List.mem_map.mp (v.row_seg h z)
            have cd : UNIT ∣ capOf (w.row h) w.segs := by
              clear el e rn rt lc c
              have cs := fun s hs => (v.cap_unit s hs).1
              revert cs
              generalize w.segs = l
              intro cs
              induction l with
              | nil => exact ⟨0, rfl⟩
              | cons x t ih =>
                simp only [capOf]
                split
                · exact cs x (List.mem_cons_self ..)
                · exact ih (fun s hs => cs s (List.mem_cons_of_mem _ hs))
            refine ⟨?_, by omega⟩
            rcases Nat.le_total (2 * capOf (w.row h) w.segs) (up need) with k | k
            · rw [Nat.max_eq_right k]; exact uu.1
            · rw [Nat.max_eq_left k]; exact Nat.dvd_trans cd (Nat.dvd_mul_left _ _)
          have t := take_some _ _ _ _ el rt cu rl rn
          have cap : need ≤ capOf (w.row h) l := by have := t.cap; omega
          subst e
          refine ⟨?_, z, fun g _ => rfl, rfl, cap, ?_, rfl, ?_, ?_⟩
          · refine inv_same_rows w v h l _ t.tiled ?_ ?_ (by omega)
            · intro g gz
              rw [t.mem g gz, retire_rows _ _ _ gz]
              constructor
              · rintro (q | q)
                · exact q.1
                · rw [q]; exact v.row_seg h z
              · intro q
                by_cases k : g = w.row h
                · exact Or.inr k
                · exact Or.inl ⟨q, k⟩
            · intro g gz q m
              rw [(t.same g gz q ((retire_rows _ _ _ gz).mpr ⟨m, q⟩)).2]
              exact (retire_other _ _ _ gz q).2
          · intro g q gz
            have k : w.row g ≠ w.row h := fun k => q (v.row_inj g h gz k)
            have a := t.same _ gz k ((retire_rows _ _ _ gz).mpr ⟨v.row_seg g gz, k⟩)
            have b := retire_other (w.row h) _ w.segs gz k
            exact ⟨a.1.trans b.1, a.2.trans b.2⟩
          · intro a n
            show blit w.mem _ _ _ a = _
            unfold blit
            rw [ite_eq_right]
            intro k
            exact n ⟨k.1, by show a < off (w.row h) l + capOf (w.row h) l; omega⟩
          · intro i hi
            have hi : i < w.len (w.row h) := by simpa [Pool.size, z] using hi
            show blit w.mem (off (w.row h) l) (off (w.row h) w.segs) (w.len (w.row h)) (off (w.row h) l + i) = _
            unfold blit
            rw [ite_eq_left (by omega), Nat.add_sub_cancel_left]

theorem grown_text (w u : Pool H) (v : SegInv w) (h : H) (need : Nat) (k : Grown w u h need) (g : H) :
    u.text g = w.text g := by
  by_cases q : g = h
  · subst q; exact text_same _ _ _ _ k.size k.keep
  · have r := k.row g q
    have sz : u.size g = w.size g := by simp only [Pool.size, r, k.len]
    apply text_same _ _ _ _ sz
    intro i hi
    have z := size_row w g (by omega)
    have c := size_cap w v g
    have s := k.same g q z
    rw [r, s.1]
    apply k.out
    intro b
    have a : InRow u.segs (w.row g) (off (w.row g) w.segs + i) := by
      unfold InRow; rw [s.1, s.2]; omega
    refine rows_apart _ _ _ _ ?_ a b
    intro e
    exact q (k.inv.row_inj g h (by rw [r]; exact z) (by rw [r, e]))

theorem store_inv (w : Pool H) (v : SegInv w) (h : H) (n : Nat) (m : Nat → UInt8)
    (c : n ≤ capOf (w.row h) w.segs) : SegInv (w.store h n m) := by
  refine ⟨v.toTiled, v.row_seg, v.seg_held, ?_, v.row_inj⟩
  intro r z
  show put w.len (w.row h) n r ≤ _
  by_cases q : r = w.row h
  · subst q; rw [put_same]; exact c
  · rw [put_other _ _ _ _ q]; exact v.len_le r z

theorem store_other (w : Pool H) (v : SegInv w) (h g : H) (n : Nat) (m : Nat → UInt8) (q : g ≠ h)
    (o : ∀ a, ¬ InRow w.segs (w.row h) a → m a = w.mem a) : (w.store h n m).text g = w.text g := by
  have sz : (w.store h n m).size g = w.size g := by
    simp only [Pool.size, Pool.store]
    by_cases z : w.row g = 0
    · simp [z]
    · simp only [z, ite_false]
      exact put_other _ _ _ _ (fun k => q (v.row_inj g h z k))
  apply text_same _ _ _ _ sz
  intro i hi
  have z := size_row w g (by omega)
  have c := size_cap w v g
  apply o
  intro b
  exact rows_apart _ _ _ _ (fun k => q (v.row_inj g h z k))
    (⟨by omega, by omega⟩ : InRow w.segs (w.row g) (off (w.row g) w.segs + i)) b

theorem store_text (w : Pool H) (h : H) (n : Nat) (m : Nat → UInt8) (z : w.row h ≠ 0) :
    (w.store h n m).text h = bytes m (off (w.row h) w.segs) n := by
  simp only [Pool.text, Pool.store, Pool.size, z, ite_false, put_same]

theorem compact_inv (w : Pool H) (v : SegInv w) : SegInv w.compact := by
  have e : w.compact.segs = w.segs.filter fun s => s.row ≠ 0 := compact_segs _ _ _ _
  refine ⟨⟨?_, ?_, ?_, ?_⟩, ?_, ?_, ?_, v.row_inj⟩
  · intro s hs
    rw [e] at hs
    exact v.cap_unit s (List.mem_filter.mp hs).1
  · rw [e]
    have := filter_total w.segs
    have := v.fits
    omega
  · intro s hs
    rw [e] at hs
    exact v.row_le s (List.mem_filter.mp hs).1
  · intro r z
    rw [e]
    exact (filter_rows w.segs r z).2.2.2 ▸ v.once r z
  · intro h z
    rw [e]
    exact (filter_rows w.segs _ z).1.mpr (v.row_seg h z)
  · intro s hs z
    rw [e] at hs
    exact v.seg_held s (List.mem_filter.mp hs).1 z
  · intro r z
    rw [e, (filter_rows w.segs r z).2.1]
    exact v.len_le r z

theorem clear_seg (w : Pool H) (v : SegInv w) (h : H) : SegInv (w.clear h) := by
  unfold Pool.clear
  split
  · exact v
  · exact store_inv w v h 0 w.mem (Nat.zero_le _)

theorem drop_seg (w : Pool H) (v : SegInv w) (h : H) : SegInv (w.drop h) := by
  unfold Pool.drop
  split
  · exact v
  · next z =>
    refine ⟨retire_tiled _ _ v.toTiled, ?_, ?_, ?_, ?_⟩
    · intro g gz
      have gz : put w.row h 0 g ≠ 0 := gz
      show put w.row h 0 g ∈ rows (retire (w.row h) w.segs)
      by_cases q : g = h
      · rw [q, put_same] at gz; exact absurd rfl gz
      · rw [put_other _ _ _ _ q] at gz ⊢
        exact (retire_rows _ _ _ gz).mpr ⟨v.row_seg g gz, fun k => q (v.row_inj g h gz k)⟩
    · intro s hs sz
      have m := (retire_rows _ _ _ sz).mp (List.mem_map.mpr ⟨s, hs, rfl⟩)
      obtain ⟨g, hg⟩ := held_row w v _ m.1 sz
      refine ⟨g, ?_⟩
      show put w.row h 0 g = _
      rw [put_other _ _ _ _ (fun k => m.2 (by rw [← hg, k]))]
      exact hg
    · intro r rz
      show put w.len (w.row h) 0 r ≤ capOf r (retire (w.row h) w.segs)
      by_cases q : r = w.row h
      · rw [q, put_same]; exact Nat.zero_le _
      · rw [put_other _ _ _ _ q, (retire_other _ _ _ rz q).2]
        exact v.len_le r rz
    · intro a b az ab
      have az : put w.row h 0 a ≠ 0 := az
      have ab : put w.row h 0 a = put w.row h 0 b := ab
      by_cases ha : a = h
      · rw [ha, put_same] at az; exact absurd rfl az
      · rw [put_other _ _ _ _ ha] at az ab
        by_cases hb : b = h
        · rw [hb, put_same] at ab; exact absurd ab az
        · rw [put_other _ _ _ _ hb] at ab
          exact v.row_inj a b az ab

theorem swap_seg (w : Pool H) (v : SegInv w) (a b : H) :
    SegInv ({ w with row := put (put w.row a (w.row b)) b (w.row a) } : Pool H) := by
  have sr : ∀ g, put (put w.row a (w.row b)) b (w.row a) g =
      w.row (if g = b then a else if g = a then b else g) := by
    intro g
    simp only [put]
    split
    · rfl
    · split <;> rfl
  refine ⟨v.toTiled, ?_, ?_, v.len_le, ?_⟩
  · intro g z
    simp only [sr] at z ⊢
    exact v.row_seg _ z
  · intro s hs z
    obtain ⟨g, hg⟩ := v.seg_held s hs z
    refine ⟨if g = b then a else if g = a then b else g, ?_⟩
    simp only [sr]
    rw [← hg]
    congr 1
    by_cases x : g = b <;> by_cases y : g = a <;> simp_all
  · intro g k z q
    simp only [sr] at z q
    have e := v.row_inj _ _ z q
    by_cases x : g = b <;> by_cases y : g = a <;> by_cases x' : k = b <;> by_cases y' : k = a <;>
      simp_all

theorem seg_step (w : Pool H) (o : SegOp H) : SegInv w → SegInv (w.step o).1 := by
  intro v
  cases o with
  | on o =>
    cases o with
    | push h c =>
      simp only [Pool.step, Pool.stepOn]
      split
      · exact v
      · next u e =>
        have k := reserve_grown w u v h _ (by omega) e
        exact store_inv u k.inv h _ _ k.cap
    | «at» h i => exact v
    | len h => exact v
    | clear h => exact clear_seg w v h
    | copy to src =>
      simp only [Pool.step, Pool.stepOn]
      split
      · exact v
      · split
        · exact clear_seg w v to
        · split
          · exact v
          · next u e =>
            have k := reserve_grown w u v to _ (by omega) e
            exact store_inv u k.inv to _ _ k.cap
    | eq a b => exact v
    | swap a b => exact swap_seg w v a b
    | drop h => exact drop_seg w v h
  | compact => exact compact_inv w v
  | freeBytes => exact v
  | largestFree => exact v
  | freeBlocks => exact v

theorem run_seg (l : List (SegOp H)) : ∀ w : Pool H, SegInv w → SegInv (w.run l) := by
  induction l with
  | nil => intro w v; exact v
  | cons o t ih => intro w v; exact ih _ (seg_step w o v)

theorem seg_run (l : List (SegOp H)) : SegInv ((Pool.zero : Pool H).run l) := run_seg l _ seg_init

theorem in_row (w : Pool H) (v : SegInv w) (h : H) (i : Nat) (l : i < capOf (w.row h) w.segs) :
    InRow w.segs (w.row h) (off (w.row h) w.segs + i) ∧ off (w.row h) w.segs + i < SIZE := by
  have := row_fits (w.row h) w.segs
  have := v.fits
  exact ⟨⟨by omega, by omega⟩, by omega⟩

theorem cells_row (w : Pool H) (v : SegInv w) (g h : H) (a : Nat) (m : (h, a) ∈ w.cells g) :
    h = g ∧ InRow w.segs (w.row h) a ∧ a < SIZE := by
  simp only [Pool.cells, List.mem_map, List.mem_range, Prod.mk.injEq] at m
  obtain ⟨i, l, rfl, rfl⟩ := m
  have := size_cap w v g
  exact ⟨rfl, in_row w v g i (by omega)⟩

theorem seg_in_block (w : Pool H) (v : SegInv w) (o : Op H) (h : H) (a : Nat) :
    ((h, a) ∈ w.reads o → InRow w.segs (w.row h) a ∧ a < SIZE) ∧
    ((h, a) ∈ w.writes o → InRow (w.stepOn o).1.segs ((w.stepOn o).1.row h) a ∧ a < SIZE) := by
  cases o with
  | push g c =>
    constructor
    · intro m
      simp only [Pool.reads] at m
      split at m
      · exact (cells_row w v g h a m).2
      · simp at m
    · intro m
      simp only [Pool.writes] at m
      simp only [Pool.stepOn]
      split at m
      · simp at m
      · next u e =>
        have k := reserve_grown w u v g _ (by omega) e
        rcases List.mem_cons.mp m with m | m
        · simp only [Prod.mk.injEq] at m
          obtain ⟨rfl, rfl⟩ := m
          exact in_row u k.inv h _ (by have := k.cap; omega)
        · split at m
          · exact (cells_row u k.inv g h a m).2
          · simp at m
  | «at» g i =>
    refine ⟨fun m => ?_, fun m => by simp [Pool.writes] at m⟩
    simp only [Pool.reads] at m
    split at m
    · next l =>
      simp only [List.mem_singleton, Prod.mk.injEq] at m
      obtain ⟨rfl, rfl⟩ := m
      have := size_cap w v h
      exact in_row w v h _ (by omega)
    · simp at m
  | len g => simp [Pool.reads, Pool.writes]
  | clear g => simp [Pool.reads, Pool.writes]
  | copy to src =>
    constructor
    · intro m
      simp only [Pool.reads] at m
      split at m
      · simp at m
      · rcases List.mem_append.mp m with m | m
        · exact (cells_row w v src h a m).2
        · split at m
          · exact (cells_row w v to h a m).2
          · simp at m
    · intro m
      simp only [Pool.writes] at m
      simp only [Pool.stepOn]
      split at m
      · simp at m
      · next q =>
        simp only [not_or] at q
        simp only [q.1, q.2, ite_false]
        split at m
        · simp at m
        · next u e =>
          have k := reserve_grown w u v to _ (by omega) e
          rcases List.mem_append.mp m with m | m
          · simp only [List.mem_map, List.mem_range, Prod.mk.injEq] at m
            obtain ⟨i, l, rfl, rfl⟩ := m
            exact in_row u k.inv to i (by have := k.cap; omega)
          · split at m
            · exact (cells_row u k.inv to h a m).2
            · simp at m
  | eq x y =>
    refine ⟨fun m => ?_, fun m => by simp [Pool.writes] at m⟩
    rcases List.mem_append.mp m with m | m
    · exact (cells_row w v x h a m).2
    · exact (cells_row w v y h a m).2
  | swap x y => simp [Pool.reads, Pool.writes]
  | drop g => simp [Pool.reads, Pool.writes]

theorem reserve_mem (w u : Pool H) (h : H) (need : Nat) (e : w.reserve h need = some u) (a : Nat)
    (n : w.moved h need = true → a ∉ (u.cells h).map Prod.snd) : u.mem a = w.mem a := by
  have ee := e
  unfold Pool.reserve at e
  split at e
  · split at e
    · simp at e
    · split at e
      · simp at e
      · simp only [Option.some.injEq] at e; subst e; rfl
  · next z =>
    split at e
    · simp only [Option.some.injEq] at e; subst e; rfl
    · next c =>
      split at e
      · simp only [Option.some.injEq] at e; subst e; rfl
      · next s =>
        have mv : w.moved h need = true := by
          simp only [Pool.moved, decide_eq_true_eq, ee, s]
          exact ⟨z, by omega, rfl, rfl⟩
        have n := n mv
        unfold Pool.renew at e
        split at e
        · simp at e
        · next l _ =>
          simp only [Option.some.injEq] at e
          subst e
          show blit w.mem _ _ _ a = _
          unfold blit
          split
          · next k =>
            refine absurd ?_ n
            simp only [Pool.cells, List.map_map, List.mem_map, List.mem_range, Function.comp, Pool.size, z, ite_false]
            exact ⟨a - off (w.row h) l, by omega, by omega⟩
          · rfl

theorem seg_writes (w : Pool H) (o : Op H) (a : Nat)
    (n : a ∉ (w.writes o).map Prod.snd) : (w.stepOn o).1.mem a = w.mem a := by
  cases o with
  | push h c =>
    simp only [Pool.stepOn]
    simp only [Pool.writes] at n
    split
    · rfl
    · next u e =>
      simp only [e, List.map_cons, List.mem_cons, not_or] at n
      show put u.mem _ _ a = _
      rw [put_other _ _ _ _ n.1]
      exact reserve_mem w u h _ e a (fun m => by simpa only [m, ite_true] using n.2)
  | «at» h i => rfl
  | len h => rfl
  | clear h => simp only [Pool.stepOn, Pool.clear]; split <;> rfl
  | copy to src =>
    simp only [Pool.stepOn]
    simp only [Pool.writes] at n
    split
    · rfl
    · next q =>
      split
      · simp only [Pool.clear]; split <;> rfl
      · next z =>
        simp only [q, z, or_self, ite_false] at n
        split
        · rfl
        · next u e =>
          simp only [e, List.map_append, List.mem_append, not_or] at n
          show blit u.mem _ _ _ a = _
          unfold blit
          split
          · next k =>
            refine absurd ?_ n.1
            simp only [List.map_map, List.mem_map, List.mem_range, Function.comp]
            exact ⟨a - off (u.row to) u.segs, by omega, by omega⟩
          · exact reserve_mem w u to _ e a (fun m => by simpa only [m, ite_true] using n.2)
  | eq a b => rfl
  | swap a b => rfl
  | drop h => simp only [Pool.stepOn, Pool.drop]; split <;> rfl

theorem clear_other (w : Pool H) (v : SegInv w) (h g : H) (q : g ≠ h) : (w.clear h).text g = w.text g := by
  unfold Pool.clear
  split
  · rfl
  · exact store_other w v h g 0 w.mem q (fun _ _ => rfl)

theorem clear_empty (w : Pool H) (h : H) : (w.clear h).text h = [] := by
  unfold Pool.clear
  split
  · next z => simp [Pool.text, Pool.size, z, bytes]
  · simp [Pool.text, Pool.size, put, bytes]

theorem compact_text (w : Pool H) (v : SegInv w) (h : H) :
    w.compact.text h = w.text h ∧ w.compact.row h = w.row h := by
  refine ⟨text_same _ _ _ _ rfl fun i hi => ?_, rfl⟩
  have c := size_cap w v h
  exact (compact_row w _ (size_row w h (by omega))).2 i (by omega)

theorem seg_frame (w : Pool H) (v : SegInv w) (o : SegOp H) (g : H) (n : g ∉ o.targets) :
    (w.step o).1.text g = w.text g := by
  cases o with
  | on o =>
    cases o with
    | push h c =>
      simp only [SegOp.targets, Op.targets, List.mem_singleton] at n
      simp only [Pool.step, Pool.stepOn]
      split
      · rfl
      · next u e =>
        have k := reserve_grown w u v h _ (by omega) e
        have c := k.cap
        refine (store_other u k.inv h g _ _ n fun a q => put_other _ _ _ _ fun j => q ?_).trans (grown_text w u v h _ k g)
        rw [j]
        exact ⟨by omega, by omega⟩
    | «at» h i => rfl
    | len h => rfl
    | clear h =>
      simp only [SegOp.targets, Op.targets, List.mem_singleton] at n
      exact clear_other w v h g n
    | copy to src =>
      simp only [SegOp.targets, Op.targets, List.mem_singleton] at n
      simp only [Pool.step, Pool.stepOn]
      split
      · rfl
      · split
        · exact clear_other w v to g n
        · split
          · rfl
          · next u e =>
            have k := reserve_grown w u v to _ (by omega) e
            have c := k.cap
            refine (store_other u k.inv to g _ _ n fun a q => ?_).trans (grown_text w u v to _ k g)
            unfold blit
            rw [ite_eq_right]
            intro j
            exact q ⟨j.1, by omega⟩
    | eq a b => rfl
    | swap a b =>
      simp only [SegOp.targets, Op.targets, List.mem_cons, List.not_mem_nil, or_false, not_or] at n
      have q : (w.step (.on (.swap a b))).1.row g = w.row g := by
        simp [Pool.step, Pool.stepOn, put, n.1, n.2]
      apply text_same
      · simp only [Pool.size, q]; rfl
      · intro i _; rw [q]; rfl
    | drop h =>
      simp only [SegOp.targets, Op.targets, List.mem_singleton] at n
      simp only [Pool.step, Pool.stepOn, Pool.drop]
      split
      · rfl
      · next z =>
        have q : put w.row h 0 g = w.row g := put_other _ _ _ _ n
        apply text_same
        · simp only [Pool.size, q]
          by_cases y : w.row g = 0
          · simp [y]
          · simp only [y, ite_false]
            exact put_other _ _ _ _ (fun k => n (v.row_inj g h y k))
        · intro i hi
          have y := size_row w g (by omega)
          simp only [q]
          rw [(retire_other _ _ _ y (fun k => n (v.row_inj g h y k))).1]
  | compact => exact (compact_text w v g).1
  | freeBytes => rfl
  | largestFree => rfl
  | freeBlocks => rfl

theorem seg_push_text (w : Pool H) (v : SegInv w) (h : H) (c : UInt8) :
    ((w.step (.on (.push h c))).2 = 1 ∧ (w.step (.on (.push h c))).1.text h = w.text h ++ [c]) ∨
    ((w.step (.on (.push h c))).2 = -1 ∧ (w.step (.on (.push h c))).1 = w) := by
  simp only [Pool.step, Pool.stepOn]
  split
  · exact Or.inr ⟨rfl, rfl⟩
  · next u e =>
    have k := reserve_grown w u v h _ (by omega) e
    refine Or.inl ⟨rfl, ?_⟩
    rw [store_text _ _ _ _ k.live, ← grown_text w u v h _ k h]
    unfold Pool.text bytes
    rw [List.range_succ, List.map_append, k.size]
    congr 1
    · apply List.map_congr_left
      intro i hi
      have hi := List.mem_range.mp hi
      exact put_other _ _ _ _ (by omega)
    · simp [put]

theorem gaps_retire (l : List Seg) (r : Nat) (z : r ≠ 0) (c : (rows l).count r ≤ 1) :
    (gaps (retire r l)).sum = (gaps l).sum + capOf r l := by
  induction l with
  | nil => rfl
  | cons s t ih =>
    have e : retire r (s :: t) = (if s.row = r then (⟨0, s.cap⟩ : Seg) else s) :: retire r t := rfl
    rw [e]
    simp only [rows_cons, List.count_cons, beq_iff_eq] at c
    by_cases k : s.row = r
    · simp only [k, ite_true] at c ⊢
      have a : r ∉ rows t := List.count_eq_zero.mp (by omega)
      have i := ih (by omega)
      rw [capOf_absent r t a] at i
      simp [gaps, capOf, k, z, i]
      omega
    · simp only [k, ite_false, capOf, gaps] at c ⊢
      have i := ih (by omega)
      split <;> simp [i] <;> omega

theorem seg_drop_text (w : Pool H) (v : SegInv w) (h : H) :
    (w.step (.on (.drop h))).1.text h = [] ∧
    (∀ g, w.row h ≠ 0 → (w.step (.on (.drop h))).1.row g ≠ w.row h) ∧
    (w.step (.on (.drop h))).1.freeBytes = w.freeBytes + (if w.row h = 0 then 0 else capOf (w.row h) w.segs) := by
  simp only [Pool.step, Pool.stepOn, Pool.drop]
  split
  · next z => exact ⟨by simp [Pool.text, Pool.size, z, bytes], fun g k => absurd z k, rfl⟩
  · next z =>
    refine ⟨by simp [Pool.text, Pool.size, put, bytes], fun g _ q => ?_, ?_⟩
    · have q : put w.row h 0 g = w.row h := q
      by_cases k : g = h
      · rw [k, put_same] at q; exact z q.symm
      · rw [put_other _ _ _ _ k] at q
        exact k (v.row_inj g h (by rw [q]; exact z) q)
    · simp only [Pool.freeBytes, retire_total, gaps_retire _ _ z (v.once _ z)]
      omega

theorem seg_clear_text (w : Pool H) (h : H) :
    (w.step (.on (.clear h))).1.text h = [] ∧ (w.step (.on (.clear h))).1.row = w.row := by
  refine ⟨clear_empty w h, ?_⟩
  simp only [Pool.step, Pool.stepOn, Pool.clear]
  split <;> rfl

theorem seg_copy_text (w : Pool H) (v : SegInv w) (to src : H) :
    ((w.step (.on (.copy to src))).2 = 1 ∧ (w.step (.on (.copy to src))).1.text to = w.text src) ∨
    ((w.step (.on (.copy to src))).2 = -1 ∧ (w.step (.on (.copy to src))).1 = w) := by
  simp only [Pool.step, Pool.stepOn]
  split
  · next q =>
    refine Or.inl ⟨rfl, text_same _ _ _ _ (by simp [Pool.size, q]) (fun i _ => by rw [q])⟩
  · next q =>
    split
    · next z => exact Or.inl ⟨rfl, by rw [clear_empty]; simp [Pool.text, z, bytes]⟩
    · split
      · exact Or.inr ⟨rfl, rfl⟩
      · next u e =>
        have k := reserve_grown w u v to _ (by omega) e
        have ne : src ≠ to := fun j => q (by rw [j])
        have sz : u.size src = w.size src := by simp only [Pool.size, k.row src ne, k.len]
        refine Or.inl ⟨rfl, ?_⟩
        rw [store_text _ _ _ _ k.live, ← grown_text w u v to _ k src]
        unfold Pool.text bytes
        rw [sz]
        apply List.map_congr_left
        intro i hi
        have hi := List.mem_range.mp hi
        simp only [blit]
        rw [ite_eq_left (by omega), Nat.add_sub_cancel_left]

theorem seg_swap_text (w : Pool H) (a b : H) :
    (w.step (.on (.swap a b))).1.text a = w.text b ∧ (w.step (.on (.swap a b))).1.text b = w.text a := by
  constructor
  · by_cases q : a = b
    · subst q; apply text_same <;> simp [Pool.step, Pool.stepOn, Pool.size, put]
    · apply text_same <;> simp [Pool.step, Pool.stepOn, Pool.size, put, q]
  · apply text_same <;> simp [Pool.step, Pool.stepOn, Pool.size, put]

theorem fill_iff (r n : Nat) (l : List Seg) : (fill r n l).isSome ↔ ∃ c ∈ gaps l, n ≤ c := by
  induction l with
  | nil => simp [fill, gaps]
  | cons s t ih =>
    by_cases z : s.row = 0
    · by_cases c : n ≤ s.cap
      · simp [fill, gaps, z, c]
      · simp only [fill, z, c, and_false, ite_false, Option.isSome_map, ih, gaps, ite_true, List.mem_cons]
        constructor
        · rintro ⟨x, h, k⟩; exact ⟨x, Or.inr h, k⟩
        · rintro ⟨x, h | h, k⟩
          · exact absurd (h ▸ k) c
          · exact ⟨x, h, k⟩
    · simp only [fill, z, false_and, ite_false, Option.isSome_map, ih, gaps]

theorem le_foldl_max (l : List Nat) : ∀ (b n : Nat), n ≤ l.foldl max b ↔ n ≤ b ∨ ∃ c ∈ l, n ≤ c := by
  induction l with
  | nil => intro b n; simp
  | cons x t ih =>
    intro b n
    simp only [List.foldl_cons, ih, List.mem_cons]
    constructor
    · rintro (h | ⟨c, h, k⟩)
      · rcases Nat.le_total b x with q | q
        · exact Or.inr ⟨x, Or.inl rfl, by omega⟩
        · exact Or.inl (by omega)
      · exact Or.inr ⟨c, Or.inr h, k⟩
    · rintro (h | ⟨c, rfl | h, k⟩)
      · exact Or.inl (by omega)
      · exact Or.inl (by omega)
      · exact Or.inr ⟨c, h, k⟩

theorem seg_largest (w : Pool H) (v : SegInv w) (r n : Nat) :
    (take r (up n) w.segs).isSome ↔ up n ≤ w.largestFree := by
  have f := v.fits
  unfold take Pool.largestFree
  rw [le_foldl_max]
  split
  · next h => simp only [Option.isSome_some, true_iff]; exact Or.inl (by omega)
  · next h =>
    rw [fill_iff]
    constructor
    · exact Or.inr
    · rintro (k | k)
      · omega
      · exact k

theorem gaps_live (l : List Seg) (h : ∀ s ∈ l, s.row ≠ 0) : gaps l = [] := by
  induction l with
  | nil => rfl
  | cons s t ih =>
    simp only [gaps, h s (List.mem_cons_self ..), ite_false]
    exact ih fun x hx => h x (List.mem_cons_of_mem _ hx)

theorem compact_free (w : Pool H) (v : SegInv w) :
    (∀ s ∈ w.compact.segs, s.row ≠ 0) ∧ SIZE - total w.compact.segs = w.freeBytes ∧
    w.compact.freeBytes = w.freeBytes ∧ w.compact.largestFree = w.freeBytes := by
  have e : w.compact.segs = w.segs.filter fun s => s.row ≠ 0 := compact_segs _ _ _ _
  have a : ∀ s ∈ w.compact.segs, s.row ≠ 0 := by
    intro s hs
    rw [e] at hs
    simpa using (List.mem_filter.mp hs).2
  have t : SIZE - total w.compact.segs = w.freeBytes := by
    have := filter_total w.segs
    have := v.fits
    rw [e]
    unfold Pool.freeBytes
    omega
  refine ⟨a, t, ?_, ?_⟩
  · rw [Pool.freeBytes, gaps_live _ a, t]; rfl
  · rw [Pool.largestFree, gaps_live _ a, t]; rfl

theorem unit_length (l : List Seg) (u : ∀ s ∈ l, UNIT ∣ s.cap ∧ 0 < s.cap) : UNIT * l.length ≤ total l := by
  induction l with
  | nil => simp [total]
  | cons s t ih =>
    have a := u s (List.mem_cons_self ..)
    have b := Nat.le_of_dvd a.2 a.1
    have c := ih fun x hx => u x (List.mem_cons_of_mem _ hx)
    simp only [List.length_cons, total, Nat.mul_add, Nat.mul_one]
    omega

theorem full_length (n : Nat) : ∀ l : List Nat, (∀ r, r < n → r + 1 ∈ l) → n ≤ l.length := by
  induction n with
  | zero => intro l _; exact Nat.zero_le _
  | succ n ih =>
    intro l h
    have m := h n (by omega)
    have k := ih (l.erase (n + 1)) fun r hr => (List.mem_erase_of_ne (by omega)).mpr (h r (by omega))
    have p := List.length_pos_of_mem m
    rw [List.length_erase_of_mem m] at k
    omega

theorem newRow_room (l : List Seg) (h : l.length < LIMIT) : (newRow l).isSome := by
  cases e : newRow l with
  | some r => rfl
  | none =>
    unfold newRow at e
    rw [List.find?_eq_none] at e
    have := full_length LIMIT (l.map Seg.row) (fun r hr => by
      have := e (r + 1) (List.mem_map.mpr ⟨r, List.mem_range.mpr hr, rfl⟩)
      simpa using this)
    rw [List.length_map] at this
    omega

theorem compact_alloc (w : Pool H) (v : SegInv w) (r n : Nat) (p : 0 < n) :
    ((take r (up n) w.compact.segs).isSome ↔ up n ≤ w.freeBytes) ∧
    (up n ≤ w.freeBytes → (newRow w.compact.segs).isSome) := by
  have c := compact_free w v
  have i := compact_inv w v
  refine ⟨by rw [seg_largest _ i, c.2.2.2], fun h => newRow_room _ ?_⟩
  have u := unit_length _ i.cap_unit
  have f := i.fits
  have q := up_unit n p
  have k := Nat.le_of_dvd q.2.1 q.1
  rw [← c.2.1] at h
  unfold UNIT at u k
  unfold LIMIT
  unfold SIZE at f h
  omega

theorem compact_in_block (w : Pool H) (v : SegInv w) (r i : Nat) (z : r ≠ 0)
    (l : i < capOf r w.segs) :
    capOf r w.compact.segs = capOf r w.segs ∧ off r w.compact.segs ≤ off r w.segs ∧
    off r w.segs + i < SIZE ∧ InRow w.compact.segs r (off r w.compact.segs + i) := by
  have e : w.compact.segs = w.segs.filter fun s => s.row ≠ 0 := compact_segs _ _ _ _
  have f := filter_rows w.segs r z
  rw [← e] at f
  have a := row_fits r w.segs
  have b := v.fits
  exact ⟨f.2.1, f.2.2.1, by omega, by omega, by rw [f.2.1]; omega⟩

end RulSem.Arena
