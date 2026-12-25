namespace RulSem.Arena

def BLOCK : Nat := 1024
def ROWS : Nat := 64
def SIZE : Nat := 65536

structure World (H : Type) where
  mem : Nat → UInt8
  used : Nat → Bool
  len : Nat → Nat
  row : H → Nat

inductive Op (H : Type) where
  | push (h : H) (c : UInt8)
  | at (h : H) (i : Int)
  | len (h : H)
  | clear (h : H)
  | copy (to src : H)
  | eq (a b : H)
  | swap (a b : H)
  | drop (h : H)

def put {A B : Type} [DecidableEq A] (f : A → B) (k : A) (v : B) : A → B :=
  fun x => if x = k then v else f x

def base (r : Nat) : Nat := (r - 1) * BLOCK

def blit (m : Nat → UInt8) (to src n : Nat) : Nat → UInt8 :=
  fun a => if to ≤ a ∧ a < to + n then m (src + (a - to)) else m a

namespace World

variable {H : Type}

def zero : World H := ⟨fun _ => 0, fun _ => false, fun _ => 0, fun _ => 0⟩

def size (w : World H) (h : H) : Nat := if w.row h = 0 then 0 else w.len (w.row h)

def text (w : World H) (h : H) : List UInt8 :=
  (List.range (w.size h)).map fun i => w.mem (base (w.row h) + i)

def free (w : World H) : Option Nat :=
  ((List.range ROWS).map (· + 1)).find? fun r => !w.used r

def room (w : World H) (h : H) : Option Nat :=
  if w.row h = 0 then w.free else some (w.row h)

variable [DecidableEq H]

def hold (w : World H) (h : H) (r n : Nat) (m : Nat → UInt8) : World H :=
  ⟨m, put w.used r true, put w.len r n, put w.row h r⟩

def clear (w : World H) (h : H) : World H :=
  if w.row h = 0 then w else { w with len := put w.len (w.row h) 0 }

def drop (w : World H) (h : H) : World H :=
  if w.row h = 0 then w
  else { w with used := put w.used (w.row h) false, len := put w.len (w.row h) 0, row := put w.row h 0 }

def step (w : World H) : Op H → World H × Int
  | .push h c =>
    if w.size h < BLOCK then
      match w.room h with
      | none => (w, -1)
      | some r => (w.hold h r (w.size h + 1) (put w.mem (base r + w.size h) c), 1)
    else (w, -1)
  | .at h i => (w, if 0 ≤ i ∧ i < w.size h then (w.mem (base (w.row h) + i.toNat)).toNat else -1)
  | .len h => (w, w.size h)
  | .clear h => (w.clear h, 0)
  | .copy to src =>
    if w.row to = w.row src then (w, 1)
    else if w.size src = 0 then (w.clear to, 1)
    else
      match w.room to with
      | none => (w, -1)
      | some r => (w.hold to r (w.size src) (blit w.mem (base r) (base (w.row src)) (w.size src)), 1)
  | .eq a b => (w, if w.text a = w.text b then 1 else 0)
  | .swap a b => ({ w with row := put (put w.row a (w.row b)) b (w.row a) }, 0)
  | .drop h => (w.drop h, 0)

def run (w : World H) : List (Op H) → World H
  | [] => w
  | o :: t => run (w.step o).1 t

def cells (w : World H) (h : H) : List (H × Nat) :=
  (List.range (w.size h)).map fun i => (h, base (w.row h) + i)

def reads (w : World H) : Op H → List (H × Nat)
  | .at h i => if 0 ≤ i ∧ i < w.size h then [(h, base (w.row h) + i.toNat)] else []
  | .copy to src => if w.row to = w.row src then [] else w.cells src
  | .eq a b => w.cells a ++ w.cells b
  | _ => []

def writes (w : World H) : Op H → List (H × Nat)
  | .push h _ =>
    if w.size h < BLOCK then
      match w.room h with
      | none => []
      | some r => [(h, base r + w.size h)]
    else []
  | .copy to src =>
    if w.row to = w.row src ∨ w.size src = 0 then []
    else
      match w.room to with
      | none => []
      | some r => (List.range (w.size src)).map fun i => (to, base r + i)
  | _ => []

end World

def Op.targets {H : Type} : Op H → List H
  | .push h _ => [h]
  | .clear h => [h]
  | .copy to _ => [to]
  | .swap a b => [a, b]
  | .drop h => [h]
  | _ => []

structure Table {H : Type} (w : World H) : Prop where
  row_used : ∀ h, w.row h ≠ 0 → w.used (w.row h) = true
  used_range : ∀ r, w.used r = true → 1 ≤ r ∧ r ≤ ROWS
  used_held : ∀ r, w.used r = true → ∃ h, w.row h = r
  len_le : ∀ r, w.len r ≤ BLOCK
  len_free : ∀ r, w.used r = false → w.len r = 0

structure Inv {H : Type} (w : World H) : Prop extends Table w where
  row_inj : ∀ g h, w.row g ≠ 0 → w.row g = w.row h → g = h

def InBlock (r a : Nat) : Prop := 1 ≤ r ∧ r ≤ ROWS ∧ base r ≤ a ∧ a < base r + BLOCK

end RulSem.Arena
