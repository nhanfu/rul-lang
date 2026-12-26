import RulSem.Arena.Model

open RulSem.Arena

def HOLDERS : Nat := 70

def mix (h : Nat) (b : Nat) : Nat := (h * 31 + b + 1) % 16777216

def hashAll (w : World Nat) : Nat := Id.run do
  let mut h := 7
  for k in [0:HOLDERS] do
    h := mix h (w.size k)
    let b := base (w.row k)
    for i in [0:w.size k] do
      h := mix h (w.mem (b + i)).toNat
  return h

structure State where
  mem : ByteArray
  used : Array Bool
  len : Array Nat
  row : Array Nat

def State.world (s : State) : World Nat :=
  ⟨fun i => s.mem.get! i, fun r => s.used.getD r false, fun r => s.len.getD r 0,
    fun h => s.row.getD h 0⟩

def State.zero : State :=
  ⟨ByteArray.mk (Array.replicate SIZE 0), Array.replicate (ROWS + 1) false,
    Array.replicate (ROWS + 1) 0, Array.replicate HOLDERS 0⟩

def one (s : State) (o : Op Nat) : State × Int :=
  let w := s.world
  let r := w.step o
  let new := (w.writes o).map fun p => (p.2, r.1.mem p.2)
  let used := Array.ofFn (n := ROWS + 1) fun i => r.1.used i.val
  let len := Array.ofFn (n := ROWS + 1) fun i => r.1.len i.val
  let row := Array.ofFn (n := HOLDERS) fun i => r.1.row i.val
  (⟨new.foldl (fun m p => m.set! p.1 p.2) s.mem, used, len, row⟩, r.2)

def pushes (h c : Nat) : Nat → State → Int → State × Int
  | 0, s, r => (s, r)
  | n + 1, s, _ =>
    let t := one s (.push h (UInt8.ofNat (c + n)))
    pushes h c n t.1 t.2

def play (w : State) (k a b : Nat) : State × Int :=
  match k with
  | 0 => one w (.push a (UInt8.ofNat b))
  | 1 => one w (.at a ((b : Int) - 2))
  | 2 => one w (.len a)
  | 3 => one w (.clear a)
  | 4 => one w (.copy a b)
  | 5 => one w (.eq a b)
  | 6 => one w (.swap a b)
  | 7 => one w (.drop a)
  | _ => pushes a b (k - 7) w 0

partial def loop (inp out : IO.FS.Stream) (w : State) : IO Unit := do
  let line ← inp.getLine
  if line.isEmpty then return
  match (line.trimAscii.toString.splitOn " ").map String.toNat? with
  | [some k, some a, some b] =>
    let r := play w k a b
    out.putStrLn s!"{r.2} {hashAll r.1.world}"
    loop inp out r.1
  | _ => throw (IO.userError s!"bad line: {line}")

def main : IO Unit := do
  loop (← IO.getStdin) (← IO.getStdout) State.zero
