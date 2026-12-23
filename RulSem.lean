/-!
# L0: a small semantics of a Rux subset

Design: `rux-lang/selfhost/design/rux-semantics-l0.md`. Lean checks the semantics; it is not a
trusted kernel for Rux (D-P25).

Subset: i64 with wrap-around, regions of fixed size, locals, `if`, `while ... @bound(n)`, `return`,
calls without recursion (at most 4 arguments), `requires` and `ensures`.
Outside it: recursion, invariants, `forall`, spec fns, u8, f64, region resizing, and everything the
design lists as outside L0.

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

/-- Why a run leaves the normal flow. `trap` carries the ISA exit code (70, 71, 72). `exit` is a
`sys_exit`; here only a failed contract (code 63, D-M16 amended). `stuck` is an ill-formed program
(unknown local, region or function, wrong argument count); the compiler rejects it. -/
inductive Stop where
  | trap (code : Nat)
  | exit (code : Nat)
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
  /-- `f(args)`; `f` is the position of the function in the program. -/
  | call (f : Nat) (args : List Expr)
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
  /-- A call, or any expression, as a statement. -/
  | expr (e : Expr)
  deriving Repr

/-- A function. Each element of `requires` and `ensures` is one run-time check. The compiler splits a
top-level `&&` of a clause into two checks (`ck_expr`), so write it here as two elements. In `ensures`
the local `"result"` is the returned value. -/
structure Fn where
  params : List String
  requires_ : List Expr := []
  ensures_ : List Expr := []
  body : List Stmt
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

/-! ## The interpreter

`cal` is the meaning of a call. It is a parameter here and is fixed by `callFn` below. -/

/-- What a call does: function number and argument values to the returned value. -/
abbrev Call := Nat → List I64 → M I64

mutual
/-- Operands and arguments left to right; `and`/`or` do not short circuit. -/
def eval (cal : Call) : Expr → M I64
  | .lit v => pure v
  | .var x => getVar x
  | .bin op a b => do
    let va ← eval cal a
    let vb ← eval cal b
    binop op va vb
  | .read r i => do
    let vi ← eval cal i
    load r vi
  | .len r => do
    let a ← getRegion r
    pure (BitVec.ofNat 64 a.size)
  | .call f args => do
    let vs ← evalList cal args
    cal f vs

def evalList (cal : Call) : List Expr → M (List I64)
  | [] => pure []
  | e :: rest => do
    let v ← eval cal e
    let vs ← evalList cal rest
    pure (v :: vs)
end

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
def exec (cal : Call) : Stmt → M Unit
  | .letVar x e => do declare x (← eval cal e)
  | .assign x e => do assignVar x (← eval cal e)
  | .store r i v => do
    let vi ← eval cal i
    let vv ← eval cal v
    store r vi vv
  -- The lowering evaluates `i` once and loads `R[i]` before it evaluates `v`.
  | .update r op i v => do
    let vi ← eval cal i
    let old ← load r vi
    let vv ← eval cal v
    store r vi (← binop op old vv)
  | .ite c thn els => do
    if (← eval cal c) == 0 then block (execList cal els) else block (execList cal thn)
  | .while_ c bound body => loop (eval cal c) (block (execList cal body)) bound
  | .ret e => do throw (.ret (← eval cal e))
  | .expr e => do
    let _ ← eval cal e

def execList (cal : Call) : List Stmt → M Unit
  | [] => pure ()
  | s :: rest => do
    exec cal s
    execList cal rest
end

/-! ## Calls and contracts -/

/-- The checks of a contract, in order. The first false one exits 63; later ones are not evaluated. -/
def check (cal : Call) : List Expr → M Unit
  | [] => pure ()
  | c :: rest => do
    if (← eval cal c) == 0 then throw (.exit 63) else check cal rest

/-- One call of `fn`. The callee has its own locals (the parameters); regions and trace are shared.
`requires` are checked on entry. `ensures` are checked after the returned expression is evaluated, with
the parameters and `result` in scope (locals of inner blocks are dropped). Falling off the end is
`stuck`: a function here returns a value. -/
def invoke (cal : Call) (fn : Fn) (args : List I64) : M I64 := fun s =>
  if args.length = fn.params.length ∧ args.length ≤ 4 then
    match (do check cal fn.requires_; execList cal fn.body)
        { s with locals := fn.params.zip args } with
    | .error (.ret v) t =>
      let frame := t.locals.drop (t.locals.length - args.length)
      match check cal fn.ensures_ { t with locals := ("result", v) :: frame } with
      | .ok _ u => .ok v { u with locals := s.locals }
      | .error e u => .error e u
    | .error e t => .error e t
    | .ok _ t => .error .stuck t
  else .error .stuck s

/-- The calls among the first `n` functions of `prog`. Function `k` can call only functions before
it, so there is no recursion and the definition is total. The compiler also traps 75 past a depth of
4096 frames or 2^20 stack units; without recursion the depth is at most the number of functions, and
stack units are not modelled. -/
def callFn (prog : List Fn) : Nat → Call
  | 0, _, _ => throw .stuck
  | n + 1, f, args =>
    if f = n then
      match prog[n]? with
      | some fn => invoke (callFn prog n) fn args
      | none => throw .stuck
    else callFn prog n f args

/-- Calls in a program. -/
abbrev call (prog : List Fn) : Call := callFn prog prog.length

/-- Run a body (of the entry function) from a state. -/
def run (prog : List Fn) (body : List Stmt) (s : State) : EStateM.Result Stop State Unit :=
  execList (call prog) body s

/-- What a run did: how it ended and the accesses it made. `none` = fell off the end. -/
def observe (body : List Stmt) (sizes : List Nat) (prog : List Fn := []) :
    Option Stop × List Access :=
  match run prog body (State.init sizes) with
  | .ok _ s => (none, s.trace)
  | .error e s => (some e, s.trace)

/-! ### Example functions (used by the tests and the theorems) -/

/-- `fn inc(x) requires 0 <= x && x < 100 ensures result > x && result <= 100 { return x + 1 }` -/
def incFn : Fn :=
  { params := ["x"]
    requires_ := [.bin .le (.lit 0) (.var "x"), .bin .lt (.var "x") (.lit 100)]
    ensures_ := [.bin .gt (.var "result") (.var "x"), .bin .le (.var "result") (.lit 100)]
    body := [.ret (.bin .add (.var "x") (.lit 1))] }

/-- `fn max2(a, b) ensures result >= a && result >= b { if a < b { return b } return a }` -/
def max2Fn : Fn :=
  { params := ["a", "b"]
    ensures_ := [.bin .ge (.var "result") (.var "a"), .bin .ge (.var "result") (.var "b")]
    body := [.ite (.bin .lt (.var "a") (.var "b")) [.ret (.var "b")] [], .ret (.var "a")] }

/-- `fn inc2(x) requires 0 <= x && x < 99 ensures result > x { return inc(inc(x)) }` -/
def inc2Fn : Fn :=
  { params := ["x"]
    requires_ := [.bin .le (.lit 0) (.var "x"), .bin .lt (.var "x") (.lit 99)]
    ensures_ := [.bin .gt (.var "result") (.var "x")]
    body := [.ret (.call 0 [.call 0 [.var "x"]])] }

/-- `fn bump(i) requires 0 <= i && i < len(a) && 0 <= a[i] && a[i] < 100 ensures result == a[i] && result > 0`
`{ a[i] = inc(a[i]) return a[i] }` with `a` the region 0. -/
def bumpFn : Fn :=
  { params := ["i"]
    requires_ := [.bin .le (.lit 0) (.var "i"), .bin .lt (.var "i") (.len 0),
      .bin .le (.lit 0) (.read 0 (.var "i")), .bin .lt (.read 0 (.var "i")) (.lit 100)]
    ensures_ := [.bin .eq (.var "result") (.read 0 (.var "i")), .bin .gt (.var "result") (.lit 0)]
    body := [.store 0 (.var "i") (.call 0 [.read 0 (.var "i")]), .ret (.read 0 (.var "i"))] }

/-- Function numbers: 0 `inc`, 1 `max2`, 2 `inc2`, 3 `bump`. -/
def examples : List Fn := [incFn, max2Fn, inc2Fn, bumpFn]

/-! ## Tests (a failing `#guard` fails the build) -/

section Tests

private abbrev n (v : Int) : Expr := .lit (BitVec.ofInt 64 v)
private abbrev v (x : String) : Expr := .var x
private def result (body : List Stmt) (sizes : List Nat := [4]) (prog : List Fn := []) :
    Option Stop :=
  (observe body sizes prog).1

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

-- Calls: value, nesting, `requires` and `ensures` failures.
#guard result [.ret (.call 0 [n 7])] [4] examples == some (.ret 8)
#guard result [.ret (.call 1 [n (-5), n 3])] [4] examples == some (.ret 3)
#guard result [.ret (.call 2 [n 7])] [4] examples == some (.ret 9)
#guard result [.ret (.call 0 [n 100])] [4] examples == some (.exit 63)
#guard result [.expr (.call 0 [n (-1)])] [4] examples == some (.exit 63)
#guard result [.ret (.call 0 [n 0])] [4] [{ incFn with ensures_ := [n 0] }] == some (.exit 63)
-- A return ends the callee only; the callee does not see the locals of the caller.
#guard result [.letVar "x" (n 1), .expr (.call 0 [n 5]), .ret (v "x")] [4] examples == some (.ret 1)
#guard result [.letVar "y" (n 1), .ret (.call 0 [])] [4] [{ params := [], body := [.ret (v "y")] }]
  == some .stuck
-- No recursion, no forward call, at most 4 parameters.
#guard result [.ret (.call 0 [])] [4] [{ params := [], body := [.ret (.call 0 [])] }] == some .stuck
#guard result [.ret (.call 0 [])] [4]
  [{ params := [], body := [.ret (.call 1 [])] }, { params := [], body := [.ret (n 1)] }] == some .stuck
#guard result [.ret (.call 0 [n 1, n 2, n 3, n 4])] [4]
  [{ params := ["a", "b", "c", "d"], body := [.ret (v "d")] }] == some (.ret 4)
#guard result [.ret (.call 0 [n 1, n 2, n 3, n 4, n 5])] [4]
  [{ params := ["a", "b", "c", "d", "e"], body := [.ret (v "e")] }] == some .stuck
-- A false check stops before the next one: exit 63, not trap 71.
#guard result [.ret (.call 3 [n 9])] [4] examples == some (.exit 63)
-- A contract runs: its reads are in the trace.
#guard observe [.expr (.call 3 [n 1])] [2] examples
  == (none, [⟨false, 0, 1, 2⟩, ⟨false, 0, 1, 2⟩,  -- requires
             ⟨false, 0, 1, 2⟩, ⟨true, 0, 1, 2⟩, ⟨false, 0, 1, 2⟩,  -- body
             ⟨false, 0, 1, 2⟩])  -- ensures
-- `R[i] op= f()` reads `R[i]` before the call, so the write of `f` to `R[i]` is lost.
#guard result [.update 0 .add (n 0) (.call 0 []), .ret (.read 0 (n 0))] [1]
  [{ params := [], body := [.store 0 (n 0) (n 10), .ret (n 1)] }] == some (.ret 1)

#eval observe (sumSquares 4) [4]

end Tests

/-! ## Theorems -/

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
theorem read_certified (prog : List Fn) (s : State) (r : Nat) (a : Array I64) (x : String)
    (i value : I64)
    (hr : s.regions[r]? = some a) (hx : s.locals.lookup x = some i)
    (lo : 0 ≤ i.toInt) (hi : i.toInt < a.size) :
    run prog [.store r (.var x) (.lit value), .ret (.read r (.var x))] s =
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

/-! ### Contracts of the example functions

Each theorem says: if the `requires` hold at the call, the call returns (no trap, and no exit 63, so
every run-time `ensures` check passed) and the returned value and final state satisfy the `ensures`. -/

/-- `x + 1` does not wrap below 100. -/
private theorem toInt_succ {x : I64} (lo : 0 ≤ x.toInt) (hi : x.toInt < 100) :
    (x + 1#64).toInt = x.toInt + 1 := by
  rw [BitVec.toInt_add, show (1#64).toInt = 1 from rfl]
  apply Int.bmod_eq_of_le <;> omega

theorem inc_contract (cal : Call) (s : State) (x : I64) (lo : 0 ≤ x.toInt) (hi : x.toInt < 100) :
    ∃ v, invoke cal incFn [x] s = .ok v s ∧ v.toInt = x.toInt + 1 := by
  have h := toInt_succ lo hi
  refine ⟨x + 1#64, ?_, h⟩
  have c1 : BitVec.sle 0#64 x = true := by simp [BitVec.sle, lo]
  have c2 : BitVec.slt x 100#64 = true := by
    simp [BitVec.slt, show (100#64).toInt = 100 from rfl, hi]
  have c3 : BitVec.slt x (x + 1#64) = true := by
    simp only [BitVec.slt, h, decide_eq_true_eq]; omega
  have c4 : BitVec.sle (x + 1#64) 100#64 = true := by
    simp only [BitVec.sle, h, show (100#64).toInt = 100 from rfl, decide_eq_true_eq]; omega
  simp [invoke, incFn, check, execList, exec, eval, binop, ofBool, getVar, bind, pure,
    EStateM.bind, EStateM.pure, get, getThe, MonadStateOf.get, EStateM.get, throw, throwThe,
    MonadExceptOf.throw, EStateM.throw, List.lookup, c1, c2, c3, c4]

theorem max2_contract (cal : Call) (s : State) (a b : I64) :
    ∃ v, invoke cal max2Fn [a, b] s = .ok v s ∧ a.toInt ≤ v.toInt ∧ b.toInt ≤ v.toInt := by
  by_cases h : a.toInt < b.toInt
  · refine ⟨b, ?_, by omega, by omega⟩
    have c1 : BitVec.slt a b = true := by simp [BitVec.slt, h]
    have c2 : BitVec.sle a b = true := by simp [BitVec.sle]; omega
    have c3 : BitVec.sle b b = true := by simp [BitVec.sle]
    simp [invoke, max2Fn, check, execList, exec, block, eval, binop, ofBool, getVar, bind, pure,
      EStateM.bind, EStateM.pure, get, getThe, MonadStateOf.get, EStateM.get, throw, throwThe,
      MonadExceptOf.throw, EStateM.throw, List.lookup, c1, c2, c3]
  · refine ⟨a, ?_, by omega, by omega⟩
    have c1 : BitVec.slt a b = false := by simp [BitVec.slt]; omega
    have c2 : BitVec.sle a a = true := by simp [BitVec.sle]
    have c3 : BitVec.sle b a = true := by simp [BitVec.sle]; omega
    simp [invoke, max2Fn, check, execList, exec, block, eval, binop, ofBool, getVar, bind, pure,
      EStateM.bind, EStateM.pure, get, getThe, MonadStateOf.get, EStateM.get, throw, throwThe,
      MonadExceptOf.throw, EStateM.throw, modify, modifyGet, MonadStateOf.modifyGet,
      EStateM.modifyGet, List.lookup, c1, c2, c3]

/-- Modular: the proof uses `inc_contract` twice, not the body of `inc`. -/
theorem inc2_contract (s : State) (x : I64) (lo : 0 ≤ x.toInt) (hi : x.toInt < 99) :
    ∃ v, call examples 2 [x] s = .ok v s ∧ x.toInt < v.toInt := by
  let t : State := { s with locals := [("x", x)] }
  obtain ⟨y, hy, ey⟩ := inc_contract (callFn examples 0) t x lo (by omega)
  obtain ⟨z, hz, ez⟩ := inc_contract (callFn examples 0) t y (by omega) (by omega)
  refine ⟨z, ?_, by omega⟩
  have inner : callFn examples 2 0 = invoke (callFn examples 0) incFn := rfl
  show invoke (callFn examples 2) inc2Fn [x] s = .ok z s
  -- Keep the callee opaque: only `hy` and `hz` say what it does.
  generalize invoke (callFn examples 0) incFn = inc at inner hy hz
  have c1 : BitVec.sle 0#64 x = true := by simp [BitVec.sle, lo]
  have c2 : BitVec.slt x 99#64 = true := by
    simp [BitVec.slt, show (99#64).toInt = 99 from rfl, hi]
  have c3 : BitVec.slt x z = true := by simp [BitVec.slt]; omega
  simp only [t] at hy hz
  simp [invoke, inc2Fn, check, execList, exec, eval, evalList, inner, binop, ofBool, getVar, bind,
    pure, EStateM.bind, EStateM.pure, get, getThe, MonadStateOf.get, EStateM.get, throw, throwThe,
    MonadExceptOf.throw, EStateM.throw, List.lookup, c1, c2, c3, hy, hz]

/-- A contract over a region, with a call: the new `a[i]` is returned, is the old one plus one, and
no other element changes. -/
theorem bump_contract (s : State) (a : Array I64) (i : I64)
    (hr : s.regions[0]? = some a) (lo : 0 ≤ i.toInt) (hi : i.toInt < a.size)
    (size : a.size < 2 ^ 63) (hn : i.toNat < a.size)
    (lo' : 0 ≤ a[i.toNat].toInt) (hi' : a[i.toNat].toInt < 100) :
    ∃ v t, call examples 3 [i] s = .ok v t ∧ 0 < v.toInt ∧ v.toInt = a[i.toNat].toInt + 1 ∧
      t.regions = s.regions.setIfInBounds 0 (a.setIfInBounds i.toNat v) ∧ t.locals = s.locals := by
  have h := toInt_succ lo' hi'
  let v := a[i.toNat] + 1#64
  have inner : callFn examples 3 0 = invoke (callFn examples 0) incFn := rfl
  have inc : ∀ u : State, invoke (callFn examples 0) incFn [a[i.toNat]] u = .ok v u := by
    intro u
    obtain ⟨w, hw, ew⟩ := inc_contract (callFn examples 0) u _ lo' hi'
    have : w = v := BitVec.eq_of_toInt_eq (by rw [ew]; exact h.symm)
    rw [hw, this]
  have hlt : 0 < s.regions.size := (Array.getElem?_eq_some_iff.mp hr).1
  have hr' : (s.regions.setIfInBounds 0 (a.setIfInBounds i.toNat v))[0]? = some (a.setIfInBounds i.toNat v) := by
    simp [hlt]
  have hn' : i.toNat < (a.setIfInBounds i.toNat v).size := by simpa using hn
  have gv : (a.setIfInBounds i.toNat v)[i.toNat]'hn' = v := by simp
  have len : (BitVec.ofNat 64 a.size).toInt = a.size := by
    rw [BitVec.toInt_eq_toNat_of_lt] <;> simp <;> omega
  have c1 : BitVec.sle 0#64 i = true := by simp [BitVec.sle, lo]
  have c2 : BitVec.slt i (BitVec.ofNat 64 a.size) = true := by
    simp only [BitVec.slt, len, decide_eq_true_eq]; exact hi
  have c3 : BitVec.sle 0#64 a[i.toNat] = true := by simp [BitVec.sle, lo']
  have c4 : BitVec.slt a[i.toNat] 100#64 = true := by
    simp [BitVec.slt, show (100#64).toInt = 100 from rfl, hi']
  have c5 : BitVec.slt 0#64 v = true := by
    have : v.toInt = a[i.toNat].toInt + 1 := h
    simp only [BitVec.slt, this, show (0#64).toInt = 0 from rfl, decide_eq_true_eq]; omega
  have ev : v.toInt = a[i.toNat].toInt + 1 := h
  refine ⟨v, { s with
      regions := s.regions.setIfInBounds 0 (a.setIfInBounds i.toNat v)
      trace := s.trace ++
        [⟨false, 0, i.toNat, a.size⟩, ⟨false, 0, i.toNat, a.size⟩, ⟨false, 0, i.toNat, a.size⟩,
         ⟨true, 0, i.toNat, a.size⟩, ⟨false, 0, i.toNat, a.size⟩, ⟨false, 0, i.toNat, a.size⟩] },
    ?_, by omega, ev, rfl, rfl⟩
  show invoke (callFn examples 3) bumpFn [i] s = _
  generalize invoke (callFn examples 0) incFn = f at inner inc
  -- Loads and the store, for any state with these regions.
  have ld : ∀ u : State, u.regions = s.regions →
      load 0 i u = .ok a[i.toNat] { u with trace := u.trace ++ [⟨false, 0, i.toNat, a.size⟩] } :=
    fun u hu => load_ok (by rw [hu]; exact hr) hn
  have st : ∀ u : State, u.regions = s.regions →
      store 0 i v u = .ok () { u with
        regions := s.regions.setIfInBounds 0 (a.setIfInBounds i.toNat v)
        trace := u.trace ++ [⟨true, 0, i.toNat, a.size⟩] } :=
    fun u hu => by
      rw [store_ok (a := a) (by rw [hu]; exact hr) hn, hu]
      rfl
  have ld' : ∀ u : State, u.regions = s.regions.setIfInBounds 0 (a.setIfInBounds i.toNat v) →
      load 0 i u = .ok v { u with trace := u.trace ++ [⟨false, 0, i.toNat, a.size⟩] } := by
    intro u hu
    rw [load_ok (a := a.setIfInBounds i.toNat v) (by rw [hu]; exact hr') hn', gv]
    simp
  have gr : ∀ u : State, u.regions = s.regions → getRegion 0 u = .ok a u := by
    intro u hu
    simp [getRegion, hu, hr, bind, pure, get, getThe, MonadStateOf.get, EStateM.get,
      EStateM.bind, EStateM.pure]
  simp [invoke, bumpFn, check, execList, exec, eval, evalList, inner, binop, ofBool, getVar, bind,
    pure, EStateM.bind, EStateM.pure, get, getThe, MonadStateOf.get, EStateM.get, throw, throwThe,
    MonadExceptOf.throw, EStateM.throw, List.lookup, gr, ld, st, ld', inc, c1, c2, c3, c4, c5]

end RulSem
