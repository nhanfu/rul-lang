import RulSem.Arena.Model

namespace RulSem.Arena

def UNIT : Nat := 64
def LIMIT : Nat := 1024

structure Seg where
  row : Nat
  cap : Nat
deriving DecidableEq

def total : List Seg → Nat
  | [] => 0
  | s :: t => s.cap + total t

def off (r : Nat) : List Seg → Nat
  | [] => 0
  | s :: t => if s.row = r then 0 else s.cap + off r t

def capOf (r : Nat) : List Seg → Nat
  | [] => 0
  | s :: t => if s.row = r then s.cap else capOf r t

def gaps : List Seg → List Nat
  | [] => []
  | s :: t => if s.row = 0 then s.cap :: gaps t else gaps t

def fill (r n : Nat) : List Seg → Option (List Seg)
  | [] => none
  | s :: t => if s.row = 0 ∧ n ≤ s.cap then some (⟨r, s.cap⟩ :: t) else (fill r n t).map (s :: ·)

def retire (r : Nat) (l : List Seg) : List Seg :=
  l.map fun s => if s.row = r then ⟨0, s.cap⟩ else s

def up (n : Nat) : Nat := (n + 63) / UNIT * UNIT

def take (r c : Nat) (l : List Seg) : Option (List Seg) :=
  if total l + c ≤ SIZE then some (l ++ [⟨r, c⟩]) else fill r c l

def widen (r c : Nat) : List Seg → Option (List Seg)
  | [] => none
  | [s] => if s.row = r then some [⟨r, c⟩] else none
  | s :: t => (widen r c t).map (s :: ·)

def newRow (l : List Seg) : Option Nat :=
  ((List.range LIMIT).map (· + 1)).find? fun r => !(l.map Seg.row).contains r

def stretch (r c : Nat) (l : List Seg) : Option (List Seg) :=
  if off r l + c ≤ SIZE then widen r c l else none

def move (m : Nat → UInt8) (a d : Nat) : Nat → Nat → UInt8
  | 0 => m
  | n + 1 => put (move m a d n) (d + n) (move m a d n (a + n))

def slide (m : Nat → UInt8) (a g n : Nat) : Nat → UInt8 := move m a (a - g) n

def slideFast (m : Nat → UInt8) (a g n : Nat) : Nat → UInt8 := blit m (a - g) a n

@[csimp] theorem slide_fast : @slide = @slideFast := by
  funext m a g n
  unfold slide slideFast
  have l : a - g ≤ a := Nat.sub_le a g
  revert l
  generalize a - g = d
  intro l
  induction n with
  | zero =>
    funext x
    simp only [move, blit]
    rw [ite_eq_right (by omega)]
  | succ n ih =>
    funext x
    simp only [move, ih, put, blit]
    by_cases q : x = d + n
    · rw [ite_eq_left q, ite_eq_right (by omega), ite_eq_left (by omega)]
      congr 1; omega
    · rw [ite_eq_right q]
      by_cases k : d ≤ x ∧ x < d + n
      · rw [ite_eq_left k, ite_eq_left (by omega)]
      · rw [ite_eq_right k, ite_eq_right (by omega)]

def compact (m : Nat → UInt8) : Nat → Nat → List Seg → (Nat → UInt8) × List Seg
  | _, _, [] => (m, [])
  | a, d, s :: t =>
    if s.row = 0 then compact m (a + s.cap) d t
    else
      let r := compact (slide m a (a - d) s.cap) (a + s.cap) (d + s.cap) t
      (r.1, s :: r.2)

def bytes (m : Nat → UInt8) (a n : Nat) : List UInt8 := (List.range n).map fun i => m (a + i)

def live (m : Nat → UInt8) : Nat → List Seg → List (Nat × Nat × List UInt8)
  | _, [] => []
  | a, s :: t =>
    if s.row = 0 then live m (a + s.cap) t else (s.row, s.cap, bytes m a s.cap) :: live m (a + s.cap) t

structure Pool (H : Type) where
  mem : Nat → UInt8
  segs : List Seg
  len : Nat → Nat
  row : H → Nat

inductive SegOp (H : Type) where
  | on (o : Op H)
  | compact
  | freeBytes
  | largestFree
  | freeBlocks

namespace Pool

variable {H : Type}

def zero : Pool H := ⟨fun _ => 0, [], fun _ => 0, fun _ => 0⟩

def size (w : Pool H) (h : H) : Nat := if w.row h = 0 then 0 else w.len (w.row h)

def text (w : Pool H) (h : H) : List UInt8 := bytes w.mem (off (w.row h) w.segs) (w.size h)

def freeBytes (w : Pool H) : Nat := SIZE - total w.segs + (gaps w.segs).sum

def largestFree (w : Pool H) : Nat := (gaps w.segs).foldl max (SIZE - total w.segs)

variable [DecidableEq H]

def renew (w : Pool H) (r need : Nat) : Option (Pool H) :=
  match take r (max (2 * capOf r w.segs) (up need)) (retire r w.segs) with
  | none => none
  | some l => some { w with mem := blit w.mem (off r l) (off r w.segs) (w.len r), segs := l }

def reserve (w : Pool H) (h : H) (need : Nat) : Option (Pool H) :=
  if w.row h = 0 then
    match newRow w.segs with
    | none => none
    | some r =>
      match take r (up need) w.segs with
      | none => none
      | some l => some { w with segs := l, row := put w.row h r }
  else if need ≤ capOf (w.row h) w.segs then some w
  else
    match stretch (w.row h) (up need) w.segs with
    | some l => some { w with segs := l }
    | none => w.renew (w.row h) need

def clear (w : Pool H) (h : H) : Pool H :=
  if w.row h = 0 then w else { w with len := put w.len (w.row h) 0 }

def drop (w : Pool H) (h : H) : Pool H :=
  if w.row h = 0 then w
  else { w with segs := retire (w.row h) w.segs, len := put w.len (w.row h) 0, row := put w.row h 0 }

def store (w : Pool H) (h : H) (n : Nat) (m : Nat → UInt8) : Pool H :=
  { w with mem := m, len := put w.len (w.row h) n }

def stepOn (w : Pool H) : Op H → Pool H × Int
  | .push h c =>
    match w.reserve h (w.size h + 1) with
    | none => (w, -1)
    | some u => (u.store h (w.size h + 1) (put u.mem (off (u.row h) u.segs + w.size h) c), 1)
  | .at h i => (w, if 0 ≤ i ∧ i < w.size h then (w.mem (off (w.row h) w.segs + i.toNat)).toNat else -1)
  | .len h => (w, w.size h)
  | .clear h => (w.clear h, 0)
  | .copy to src =>
    if w.row to = w.row src then (w, 1)
    else if w.size src = 0 then (w.clear to, 1)
    else
      match w.reserve to (w.size src) with
      | none => (w, -1)
      | some u =>
        (u.store to (w.size src) (blit u.mem (off (u.row to) u.segs) (off (u.row src) u.segs) (w.size src)), 1)
  | .eq a b => (w, if w.text a = w.text b then 1 else 0)
  | .swap a b => ({ w with row := put (put w.row a (w.row b)) b (w.row a) }, 0)
  | .drop h => (w.drop h, 0)

def compact (w : Pool H) : Pool H :=
  let r := RulSem.Arena.compact w.mem 0 0 w.segs
  { w with mem := r.1, segs := r.2 }

def step (w : Pool H) : SegOp H → Pool H × Int
  | .on o => w.stepOn o
  | .compact => (w.compact, (total w.segs : Int) - total w.compact.segs)
  | .freeBytes => (w, w.freeBytes)
  | .largestFree => (w, w.largestFree)
  | .freeBlocks => (w, (gaps w.segs).length)

def run (w : Pool H) : List (SegOp H) → Pool H
  | [] => w
  | o :: t => run (w.step o).1 t

def cells (w : Pool H) (h : H) : List (H × Nat) :=
  (List.range (w.size h)).map fun i => (h, off (w.row h) w.segs + i)

def moved (w : Pool H) (h : H) (need : Nat) : Bool :=
  w.row h ≠ 0 ∧ capOf (w.row h) w.segs < need ∧ (stretch (w.row h) (up need) w.segs).isNone ∧
    (w.reserve h need).isSome

def reads (w : Pool H) : Op H → List (H × Nat)
  | .push h _ => if w.moved h (w.size h + 1) then w.cells h else []
  | .at h i => if 0 ≤ i ∧ i < w.size h then [(h, off (w.row h) w.segs + i.toNat)] else []
  | .copy to src =>
    if w.row to = w.row src then []
    else w.cells src ++ (if w.moved to (w.size src) then w.cells to else [])
  | .eq a b => w.cells a ++ w.cells b
  | _ => []

def writes (w : Pool H) : Op H → List (H × Nat)
  | .push h _ =>
    match w.reserve h (w.size h + 1) with
    | none => []
    | some u =>
      (h, off (u.row h) u.segs + w.size h) :: if w.moved h (w.size h + 1) then u.cells h else []
  | .copy to src =>
    if w.row to = w.row src ∨ w.size src = 0 then []
    else
      match w.reserve to (w.size src) with
      | none => []
      | some u =>
        ((List.range (w.size src)).map fun i => (to, off (u.row to) u.segs + i)) ++
          if w.moved to (w.size src) then u.cells to else []
  | _ => []

end Pool

def SegOp.targets {H : Type} : SegOp H → List H
  | .on o => o.targets
  | _ => []

def InRow (l : List Seg) (r a : Nat) : Prop := off r l ≤ a ∧ a < off r l + capOf r l

def InAt (l : List Seg) (i a : Nat) : Prop :=
  ∃ s, l[i]? = some s ∧ total (l.take i) ≤ a ∧ a < total (l.take i) + s.cap

structure Tiled (l : List Seg) : Prop where
  cap_unit : ∀ s ∈ l, UNIT ∣ s.cap ∧ 0 < s.cap
  fits : total l ≤ SIZE
  row_le : ∀ s ∈ l, s.row ≤ LIMIT
  once : ∀ r, r ≠ 0 → (l.map Seg.row).count r ≤ 1

structure SegInv {H : Type} (w : Pool H) : Prop extends Tiled w.segs where
  row_seg : ∀ h, w.row h ≠ 0 → w.row h ∈ w.segs.map Seg.row
  seg_held : ∀ s ∈ w.segs, s.row ≠ 0 → ∃ h, w.row h = s.row
  len_le : ∀ r, r ≠ 0 → w.len r ≤ capOf r w.segs
  row_inj : ∀ g h, w.row g ≠ 0 → w.row g = w.row h → g = h

end RulSem.Arena
