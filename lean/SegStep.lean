import RulSem.Arena.SegModel

open RulSem.Arena

def HOLDERS : Nat := 1100

def mix (h : Nat) (b : Nat) : Nat := (h * 31 + b + 1) % 16777216

def hashAll (w : Pool Nat) (wide : Nat) : Nat := Id.run do
  let mut h := 7
  for k in [0:wide] do
    let n := w.size k
    h := mix h n
    if n ≠ 0 then
      let b := off (w.row k) w.segs
      for i in [0:n] do
        h := mix h (w.mem (b + i)).toNat
  return h

structure State where
  mem : ByteArray
  segs : List Seg
  len : Array Nat
  row : Array Nat
  wide : Nat

def State.pool (s : State) : Pool Nat :=
  ⟨fun i => s.mem.get! i, s.segs, fun r => s.len.getD r 0, fun h => s.row.getD h 0⟩

def State.zero : State :=
  ⟨ByteArray.mk (Array.replicate SIZE 0), [], Array.replicate (LIMIT + 1) 0, Array.replicate HOLDERS 0, 70⟩

def touched (w u : Pool Nat) : SegOp Nat → List Nat
  | .on o => (w.writes o).map Prod.snd
  | .compact => List.range (total u.segs)
  | _ => []

def one (s : State) (o : SegOp Nat) : State × Int :=
  let w := s.pool
  let r := w.step o
  let new := (touched w r.1 o).map fun a => (a, r.1.mem a)
  let len := Array.ofFn (n := LIMIT + 1) fun i => r.1.len i.val
  let row := Array.ofFn (n := HOLDERS) fun i => r.1.row i.val
  (⟨new.foldl (fun m p => m.set! p.1 p.2) s.mem, r.1.segs, len, row, s.wide⟩, r.2)

def pushes (h c : Nat) : Nat → State → Int → State × Int
  | 0, s, r => (s, r)
  | n + 1, s, _ =>
    let t := one s (.on (.push h (UInt8.ofNat (c + n))))
    pushes h c n t.1 t.2

def play (w : State) (k a b : Nat) : State × Int :=
  match k with
  | 0 => one w (.on (.push a (UInt8.ofNat b)))
  | 1 => one w (.on (.at a ((b : Int) - 2)))
  | 2 => one w (.on (.len a))
  | 3 => one w (.on (.clear a))
  | 4 => one w (.on (.copy a b))
  | 5 => one w (.on (.eq a b))
  | 6 => one w (.on (.swap a b))
  | 7 => one w (.on (.drop a))
  | 8 => one w .compact
  | 9 => one w .freeBytes
  | 10 => one w .largestFree
  | 11 => one w .freeBlocks
  | 12 => ({ w with wide := a }, 0)
  | _ => pushes a b (k - 20) w 0

partial def loop (inp out : IO.FS.Stream) (w : State) : IO Unit := do
  let line ← inp.getLine
  if line.isEmpty then return
  match (line.trimAscii.toString.splitOn " ").map String.toNat? with
  | [some k, some a, some b] =>
    let r := play w k a b
    out.putStrLn s!"{r.2} {hashAll r.1.pool r.1.wide}"
    loop inp out r.1
  | _ => throw (IO.userError s!"bad line: {line}")

def main : IO Unit := do
  loop (← IO.getStdin) (← IO.getStdout) State.zero
