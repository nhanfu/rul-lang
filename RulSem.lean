/-!
# L0: a small semantics of a Rux subset

Design: `rux-lang/selfhost/design/rux-semantics-l0.md`. Lean checks the semantics; it is not a
trusted kernel for Rux (D-P25).

Subset: i64 with wrap-around, regions of fixed size, locals, `if`, `while ... @bound(n)`, `return`.
Outside it: calls, contracts, u8, f64, region resizing, and everything the design lists as outside L0.

The semantics is the interpreter below (a definitional interpreter, total because every loop has a
bound). A condition is an i64: zero is false, any other value is true.
-/
namespace RulSem

/-! ## Values and state -/

abbrev I64 := BitVec 64

/-- One region access. `len` is the length of the region at the access. -/
structure Access where
  write : Bool
  region : Nat
  index : Nat
  len : Nat
  deriving Repr, DecidableEq

structure State where
  /-- Newest first: a lookup finds the innermost declaration. -/
  locals : List (String × I64) := []
  regions : Array (Array I64) := #[]
  trace : List Access := []
  deriving Repr, DecidableEq

/-- A state with one zeroed region per size, numbered from 0. -/
def State.init (sizes : List Nat) : State :=
  { regions := (sizes.map (Array.replicate · (0 : I64))).toArray }

/-- Why a run leaves the normal flow. `trap` carries the ISA exit code (70, 71, 72).
`stuck` is an ill-formed program (unknown local or region); a type checker would reject it. -/
inductive Stop where
  | trap (code : Nat)
  | ret (value : I64)
  | stuck
  deriving Repr, DecidableEq

abbrev M := EStateM Stop State

/-! ## Syntax -/

inductive BinOp where
  | add | sub | mul | div | rem
  | and | or | xor | shl | shr | sar
  | eq | ne | lt | le | gt | ge | ult
  deriving Repr, DecidableEq

inductive Expr where
  | lit (v : I64)
  | var (x : String)
  | bin (op : BinOp) (a b : Expr)
  | read (r : Nat) (i : Expr)
  | len (r : Nat)
  deriving Repr

inductive Stmt where
  /-- `let x = e` and `var x = e`; mutability is a front-end rule. -/
  | letVar (x : String) (e : Expr)
  | assign (x : String) (e : Expr)
  /-- `R[i] = v` -/
  | store (r : Nat) (i v : Expr)
  /-- `R[i] op= v` -/
  | update (r : Nat) (op : BinOp) (i v : Expr)
  | ite (c : Expr) (thn els : List Stmt)
  /-- `while c @bound(n) { body }` -/
  | while_ (c : Expr) (bound : Nat) (body : List Stmt)
  | ret (e : Expr)
  deriving Repr

/-! ## Operators -/

def ofBool (b : Bool) : I64 := if b then 1 else 0

/-- `/` and `%` truncate toward zero; zero divisor and `MIN / -1` trap 72. -/
def divTraps (a b : I64) : Bool := b == 0 || (a == BitVec.intMin 64 && b == -1)

/-- The shift count is taken `& 63`. -/
def shiftCount (b : I64) : Nat := (b &&& 63).toNat

def binop (op : BinOp) (a b : I64) : M I64 :=
  match op with
  | .add => pure (a + b)
  | .sub => pure (a - b)
  | .mul => pure (a * b)
  | .div => if divTraps a b then throw (.trap 72) else pure (a.sdiv b)
  | .rem => if divTraps a b then throw (.trap 72) else pure (a.srem b)
  | .and => pure (a &&& b)
  | .or  => pure (a ||| b)
  | .xor => pure (a ^^^ b)
  | .shl => pure (a <<< shiftCount b)
  | .shr => pure (a >>> shiftCount b)
  | .sar => pure (a.sshiftRight (shiftCount b))
  | .eq  => pure (ofBool (a == b))
  | .ne  => pure (ofBool (a != b))
  | .lt  => pure (ofBool (a.slt b))
  | .le  => pure (ofBool (a.sle b))
  | .gt  => pure (ofBool (b.slt a))
  | .ge  => pure (ofBool (b.sle a))
  | .ult => pure (ofBool (a.ult b))

/-! ## Locals and regions -/

def getVar (x : String) : M I64 := do
  match (← get).locals.lookup x with
  | some v => pure v
  | none => throw .stuck

def declare (x : String) (v : I64) : M Unit :=
  modify fun s => { s with locals := (x, v) :: s.locals }

/-- Replace the newest binding of `x`. -/
def setFirst (x : String) (v : I64) : List (String × I64) → List (String × I64)
  | [] => []
  | (y, w) :: rest => if x == y then (y, v) :: rest else (y, w) :: setFirst x v rest

def assignVar (x : String) (v : I64) : M Unit := do
  let _ ← getVar x
  modify fun s => { s with locals := setFirst x v s.locals }

def getRegion (r : Nat) : M (Array I64) := do
  match (← get).regions[r]? with
  | some a => pure a
  | none => throw .stuck

def record (a : Access) : M Unit :=
  modify fun s => { s with trace := s.trace ++ [a] }

/-- The bounds check is an unsigned compare: trap 71, else the access goes to the trace. -/
def load (r : Nat) (i : I64) : M I64 := do
  let a ← getRegion r
  match a[i.toNat]? with
  | some v =>
    record ⟨false, r, i.toNat, a.size⟩
    pure v
  | none => throw (.trap 71)

def store (r : Nat) (i v : I64) : M Unit := do
  let a ← getRegion r
  if i.toNat < a.size then
    record ⟨true, r, i.toNat, a.size⟩
    modify fun s => { s with regions := s.regions.set! r (a.set! i.toNat v) }
  else throw (.trap 71)

/-! ## The interpreter -/

/-- Operands left to right; `and`/`or` do not short circuit. -/
def eval : Expr → M I64
  | .lit v => pure v
  | .var x => getVar x
  | .bin op a b => do
    let va ← eval a
    let vb ← eval b
    binop op va vb
  | .read r i => do
    let vi ← eval i
    load r vi
  | .len r => do
    let a ← getRegion r
    pure (BitVec.ofNat 64 a.size)

/-- `fuel` is the number of back edges left. As in the backend, the body runs, then the back edge
takes one unit of fuel or traps 70; so `@bound(n)` allows `n` iterations. -/
def loop (cond : M I64) (body : M Unit) (fuel : Nat) : M Unit := do
  if (← cond) == 0 then
    pure ()
  else
    body
    match fuel with
    | 0 => throw (.trap 70)
    | k + 1 => loop cond body k

/-- Run `m` and then drop the locals it declared. -/
def block (m : M Unit) : M Unit := do
  let n := (← get).locals.length
  m
  modify fun s => { s with locals := s.locals.drop (s.locals.length - n) }

mutual
def exec : Stmt → M Unit
  | .letVar x e => do declare x (← eval e)
  | .assign x e => do assignVar x (← eval e)
  | .store r i v => do
    let vi ← eval i
    let vv ← eval v
    store r vi vv
  -- The lowering loads `R[i]` before it evaluates `v`, and evaluates `i` once.
  | .update r op i v => do
    let vi ← eval i
    let old ← load r vi
    let vv ← eval v
    store r vi (← binop op old vv)
  | .ite c thn els => do
    if (← eval c) == 0 then block (execList els) else block (execList thn)
  | .while_ c bound body => loop (eval c) (block (execList body)) bound
  | .ret e => do throw (.ret (← eval e))

def execList : List Stmt → M Unit
  | [] => pure ()
  | s :: rest => do
    exec s
    execList rest
end

/-- Run a function body from a state. -/
def run (body : List Stmt) (s : State) : EStateM.Result Stop State Unit := execList body s

/-- What a run did: how it ended and the accesses it made. `none` = fell off the end. -/
def observe (body : List Stmt) (sizes : List Nat) : Option Stop × List Access :=
  match run body (State.init sizes) with
  | .ok _ s => (none, s.trace)
  | .error e s => (some e, s.trace)

/-! ## Tests (a failing `#guard` fails the build) -/

section Tests

private abbrev n (v : Int) : Expr := .lit (BitVec.ofInt 64 v)
private abbrev v (x : String) : Expr := .var x
private def result (body : List Stmt) (sizes : List Nat := [4]) : Option Stop :=
  (observe body sizes).1

/-- Fill a[k] = k * k for k in 0..3, then return the sum of the region. -/
private def sumSquares (bound : Nat) : List Stmt :=
  [ .letVar "k" (n 0),
    .while_ (.bin .lt (v "k") (.len 0)) bound
      [ .store 0 (v "k") (.bin .mul (v "k") (v "k")),
        .assign "k" (.bin .add (v "k") (n 1)) ],
    .letVar "s" (n 0),
    .assign "k" (n 0),
    .while_ (.bin .lt (v "k") (.len 0)) bound
      [ .assign "s" (.bin .add (v "s") (.read 0 (v "k"))),
        .assign "k" (.bin .add (v "k") (n 1)) ],
    .ret (v "s") ]

#guard result (sumSquares 4) == some (.ret 14)
-- `@bound(n)` allows exactly n iterations.
#guard result (sumSquares 3) == some (.trap 70)
-- Index past the end, and a negative index (unsigned compare).
#guard result [.ret (.read 0 (n 4))] == some (.trap 71)
#guard result [.ret (.read 0 (n (-1)))] == some (.trap 71)
#guard result [.store 0 (n 4) (n 1)] == some (.trap 71)
-- Division.
#guard result [.ret (.bin .div (n (-7)) (n 2))] == some (.ret (BitVec.ofInt 64 (-3)))
#guard result [.ret (.bin .rem (n (-7)) (n 2))] == some (.ret (BitVec.ofInt 64 (-1)))
#guard result [.ret (.bin .div (n 1) (n 0))] == some (.trap 72)
#guard result [.ret (.bin .rem (.lit (BitVec.intMin 64)) (n (-1)))] == some (.trap 72)
-- Wrap-around, shift count, signed and unsigned compare.
#guard result [.ret (.bin .add (n (2^63 - 1)) (n 1))] == some (.ret (BitVec.intMin 64))
#guard result [.ret (.bin .shl (n 1) (n 65))] == some (.ret 2)
#guard result [.ret (.bin .sar (n (-8)) (n 1))] == some (.ret (BitVec.ofInt 64 (-4)))
#guard result [.ret (.bin .lt (n (-1)) (n 0))] == some (.ret 1)
#guard result [.ret (.bin .ult (n (-1)) (n 0))] == some (.ret 0)
-- `&&` evaluates both operands: the second one still traps.
#guard result [.ret (.bin .and (n 0) (.read 0 (n 9)))] == some (.trap 71)
-- A `let` ends with its block.
#guard result [.ite (n 1) [.letVar "x" (n 1)] [], .ret (v "x")] == some .stuck
-- `R[i] op= v` reads `R[i]` before it evaluates `v`.
#guard observe [.update 0 .add (n 0) (.read 0 (n 1))] [2]
  == (none, [⟨false, 0, 0, 2⟩, ⟨false, 0, 1, 2⟩, ⟨true, 0, 0, 2⟩])

#eval observe (sumSquares 4) [4]

end Tests

/-! ## Theorem -/

private theorem load_ok {s : State} {r : Nat} {a : Array I64} {i : I64}
    (hr : s.regions[r]? = some a) (hn : i.toNat < a.size) :
    load r i s = .ok a[i.toNat] { s with trace := s.trace ++ [⟨false, r, i.toNat, a.size⟩] } := by
  simp [load, getRegion, record, hr, hn, bind, pure, get, getThe, MonadStateOf.get, EStateM.get,
    EStateM.bind, EStateM.pure, modify, modifyGet, MonadStateOf.modifyGet, EStateM.modifyGet]

private theorem store_ok {s : State} {r : Nat} {a : Array I64} {i v : I64}
    (hr : s.regions[r]? = some a) (hn : i.toNat < a.size) :
    store r i v s = .ok ()
      { s with
        regions := s.regions.set! r (a.set! i.toNat v)
        trace := s.trace ++ [⟨true, r, i.toNat, a.size⟩] } := by
  simp [store, getRegion, record, hr, hn, bind, pure, get, getThe, MonadStateOf.get, EStateM.get,
    EStateM.bind, EStateM.pure, modify, modifyGet, MonadStateOf.modifyGet, EStateM.modifyGet]

/-- Under the certificate `0 <= i < N` (signed, as the kernel states it; `N` is the size of the
region), writing `value` to `R[i]` and reading `R[i]` back does not trap, returns `value`, and
makes exactly two accesses, both at index `i` of a region of length `N`. -/
theorem read_certified (s : State) (r : Nat) (a : Array I64) (x : String) (i value : I64)
    (hr : s.regions[r]? = some a) (hx : s.locals.lookup x = some i)
    (lo : 0 ≤ i.toInt) (hi : i.toInt < a.size) :
    run [.store r (.var x) (.lit value), .ret (.read r (.var x))] s =
      .error (.ret value)
        { s with
          regions := s.regions.set! r (a.set! i.toNat value)
          trace := s.trace ++ [⟨true, r, i.toNat, a.size⟩, ⟨false, r, i.toNat, a.size⟩] } := by
  -- The signed certificate implies the unsigned check of the backend.
  have hn : i.toNat < a.size := by
    rw [BitVec.toInt_eq_toNat_cond] at lo hi
    split at lo <;> simp_all <;> omega
  have hlt : r < s.regions.size := (Array.getElem?_eq_some_iff.mp hr).1
  have hr' : (s.regions.set! r (a.set! i.toNat value))[r]? = some (a.set! i.toNat value) := by
    simp [hlt]
  have hn' : i.toNat < (a.set! i.toNat value).size := by simpa using hn
  have get_x : ∀ t : State, t.locals = s.locals → getVar x t = .ok i t := by
    intro t ht
    simp [getVar, ht, hx, bind, pure, get, getThe, MonadStateOf.get, EStateM.get, EStateM.bind,
      EStateM.pure]
  simp only [run, execList, exec, eval, bind, pure, EStateM.bind, EStateM.pure, get_x,
    store_ok hr hn]
  simp only [load_ok (s := { s with
      regions := s.regions.set! r (a.set! i.toNat value)
      trace := s.trace ++ [⟨true, r, i.toNat, a.size⟩] }) hr' hn']
  simp [throw, throwThe, MonadExceptOf.throw, EStateM.throw]

end RulSem
