import RulSem.CrossCheckerRules

namespace RulSem.CrossChecker

abbrev Poly := List (List Nat × Int)

def constant (c : Int) : Poly := if c = 0 then [] else [([], c)]

def polyMerge : Poly → Poly → Poly
  | [], q => q
  | p, [] => p
  | (x, a) :: p, (y, b) :: q =>
    if x = y then
      if a + b = 0 then polyMerge p q else (x, a + b) :: polyMerge p q
    else if x < y then (x, a) :: polyMerge p ((y, b) :: q)
    else (y, b) :: polyMerge ((x, a) :: p) q
termination_by p q => p.length + q.length

def polyScale (c : Int) (p : Poly) : Poly := if c = 0 then [] else p.map fun t => (t.1, c * t.2)

def joined (x y : List Nat) : List Nat := x.merge y

def termTimes (x : List Nat) (c : Int) : Poly → Poly
  | [] => []
  | (y, d) :: q => polyMerge [(joined x y, c * d)] (termTimes x c q)

def allTimes : Poly → Poly → Poly
  | [], _ => []
  | (x, c) :: p, q => polyMerge (termTimes x c q) (allTimes p q)

def capped (p : Poly) : Option Poly :=
  if (p.all fun t => within numberLimit t.2 && t.1.length ≤ 8) && p.length ≤ 64 then some p else none

def polyPlus (p q : Poly) (c : Int) : Option Poly := capped (polyMerge p (polyScale c q))

def polyTimes (p q : Poly) : Option Poly := capped (allTimes p q)

def polyKey (p : Poly) : List (List Int) := p.map fun t => t.2 :: t.1.map Int.ofNat

inductive Atom where
  | name (x : Name)
  | app (function : Name) (argument : Poly)
  | ilog2 (argument : Poly)
  | min (left right : Poly)
  deriving DecidableEq, Hashable

def Poly.atoms (p : Poly) : List Nat := p.flatMap (·.1)

def Atom.refs : Atom → List Nat
  | .name _ => []
  | .app _ p => Poly.atoms p
  | .ilog2 p => Poly.atoms p
  | .min p q => Poly.atoms p ++ Poly.atoms q

structure Known where
  atom : Atom
  names : List Name

structure Table where
  atoms : Array Known := #[]
  index : Std.HashMap Atom Nat := ∅
  meanings : Std.HashMap Name Poly := ∅

def Table.namesOf (s : Table) (i : Nat) : List Name := (s.atoms[i]?.map (·.names)).getD []

def Table.names (s : Table) (l : List Nat) : List Name :=
  l.foldl (fun found i => (s.namesOf i).foldl (fun found x => if found.contains x then found else x :: found) found) []

def Table.namesFor (s : Table) : Atom → List Name
  | .name x => [x]
  | a => s.names a.refs

def intern (s : Table) (a : Atom) : Option (Table × Poly) :=
  match s.index[a]? with
  | some i => if s.atoms[i]?.map (·.atom) = some a then some (s, [([i], 1)]) else none
  | none =>
    if a.refs.all (· < s.atoms.size) then
      let names := s.namesFor a
      let i := s.atoms.size
      if a.refs.all fun j => (s.namesOf j).all names.contains then
        some ({ s with atoms := s.atoms.push ⟨a, names⟩, index := s.index.insert a i }, [([i], 1)])
      else none
    else none

def least (s : Table) (p q : Poly) : Option (Table × Poly) :=
  match polyMerge q (polyScale (-1) p) with
  | [] => some (s, p)
  | [([], c)] => some (s, if 0 ≤ c then p else q)
  | _ => intern s (if polyKey q < polyKey p then .min q p else .min p q)

def sumOf (look : Table → Name → Option (Table × Poly)) : Table → List (Name × Int) → Option (Table × Poly)
  | s, [] => some (s, [])
  | s, (x, c) :: rest => do
    let (s, p) ← look s x
    let (s, q) ← sumOf look s rest
    some (s, polyMerge (polyScale c p) q)

def formOf (look : Table → Name → Option (Table × Poly)) (s : Table) (f : Lin) : Option (Table × Poly) := do
  let (s, p) ← sumOf look s f.terms
  let p ← capped (polyMerge (constant f.const) p)
  some (s, p)

def newMeaning (F : File) (look : Table → Name → Option (Table × Poly)) (s : Table) (x : Name) :
    Option (Table × Poly) :=
  match F.meaning? x with
  | some (.mono a b) => do
    let (s, p) ← look s a
    let (s, q) ← look s b
    let r ← polyTimes p q
    some (s, r)
  | some (.app f argument) => do
    let (s, p) ← formOf look s argument
    intern s (.app f p)
  | some (.ilog2 argument) => do
    let (s, p) ← formOf look s argument
    intern s (.ilog2 p)
  | some (.min a b) => do
    let (s, p) ← formOf look s a
    let (s, q) ← formOf look s b
    least s p q
  | _ => intern s (.name x)

def nameForm (F : File) : Nat → Table → Name → Option (Table × Poly)
  | 0, _, _ => none
  | fuel + 1, s, x =>
    match s.meanings[x]? with
    | some p => some (s, p)
    | none => do
      let (s, p) ← newMeaning F (nameForm F fuel) s x
      some ({ s with meanings := s.meanings.insert x p }, p)

def normal (F : File) (s : Table) (f : Lin) : Option (Table × Poly) := formOf (nameForm F F.size) s f

structure Placing where
  table : Table
  images : Std.HashMap Nat Poly

def productImage (look : Placing → Nat → Option (Placing × Poly)) :
    Placing → Poly → List Nat → Option (Placing × Poly)
  | s, p, [] => some (s, p)
  | s, p, a :: rest => do
    let (s, q) ← look s a
    let r ← polyTimes p q
    productImage look s r rest

def sumImage (look : Placing → Nat → Option (Placing × Poly)) : Placing → Poly → Option (Placing × Poly)
  | s, [] => some (s, [])
  | s, (x, c) :: rest => do
    let (s, p) ← productImage look s [([], 1)] x
    let (s, q) ← sumImage look s rest
    some (s, polyMerge (polyScale c p) q)

def polyImage (look : Placing → Nat → Option (Placing × Poly)) (s : Placing) (p : Poly) :
    Option (Placing × Poly) := do
  let (s, q) ← sumImage look s p
  let q ← capped q
  some (s, q)

def Placing.keep (s : Placing) (r : Table × Poly) : Placing × Poly := ({ s with table := r.1 }, r.2)

def newImage (parameters : List (Name × Poly)) (look : Placing → Nat → Option (Placing × Poly))
    (s : Placing) (a : Atom) : Option (Placing × Poly) :=
  match a with
  | .name x => (parameters.find? fun t => t.1 = x).map fun t => (s, t.2)
  | .app f p => do
    let (s, p) ← polyImage look s p
    (intern s.table (.app f p)).map s.keep
  | .ilog2 p => do
    let (s, p) ← polyImage look s p
    (intern s.table (.ilog2 p)).map s.keep
  | .min p q => do
    let (s, p) ← polyImage look s p
    let (s, q) ← polyImage look s q
    (least s.table p q).map s.keep

def atomImage (parameters : List (Name × Poly)) : Nat → Placing → Nat → Option (Placing × Poly)
  | 0, _, _ => none
  | fuel + 1, s, i =>
    match s.images[i]? with
    | some p => some (s, p)
    | none => do
      let known ← s.table.atoms[i]?
      let (s, p) ← newImage parameters (atomImage parameters fuel) s known.atom
      some ({ s with images := s.images.insert i p }, p)

def placed (s : Table) (parameters : List (Name × Poly)) (clause : Poly) : Option (Table × Poly) :=
  (polyImage (atomImage parameters (s.atoms.size + 1)) ⟨s, ∅⟩ clause).map fun r => (r.1.table, r.2)

def isClosed (s : Table) (B : Block) (p : Poly) : Bool :=
  (Poly.atoms p).all fun i => i < s.atoms.size && (s.namesOf i).all B.parameters.contains

def closedForm (F : File) (s : Table) (B : Block) (f : Lin) : Option (Table × Poly) := do
  let (s, p) ← normal F s f
  if isClosed s B p then some (s, p) else none

def shown (F : File) (all : Array Obligation) (s : Table) (i : Nat) (want : Poly) : Option Table := do
  let o ← all[i - 1]?
  let (s, p) ← normal F s o.goal
  if o.rule.scope.isNone && p = want then some s else none

def closedHyps (F : File) (B : Block) : Table → List (Tag × Lin) → Option Table
  | s, [] => some s
  | s, (tag, f) :: rest => do
    let (s, _) ← closedForm F s B f
    if tag = .req ∨ tag = .law then closedHyps F B s rest else none

def shownClosed (F : File) (all : Array Obligation) (s : Table) (B : Block) (i : Nat) (want : Poly) :
    Option Table := do
  let s ← shown F all s i want
  let o ← all[i - 1]?
  closedHyps F B s o.hyps

structure Measure where
  steps : Poly
  selfs : Nat

abbrev Clauses := List (Block × Poly)

def repeated (m : Measure) (count : Poly) : Option Measure := do
  let each ← polyPlus m.steps [([], 1)] 1
  let all ← polyTimes count each
  let total ← polyPlus [([], 1)] all 1
  if m.selfs = 0 then some ⟨total, 0⟩ else none

def argumentForms (F : File) : Table → List Lin → Option (Table × List Poly)
  | s, [] => some (s, [])
  | s, f :: rest => do
    let (s, p) ← normal F s f
    let (s, ps) ← argumentForms F s rest
    some (s, p :: ps)

def measured (F : File) (all : Array Obligation) (earlier : Clauses) (B : Block) (s : Table)
    (done : Array Measure) : Shape → Option (Table × Measure)
  | .zero => some (s, ⟨[], 0⟩)
  | .one => some (s, ⟨[([], 1)], 0⟩)
  | .self => if 1 ≤ B.depth then some (s, ⟨[], 1⟩) else none
  | .seq a b => do
    let p ← done[a - 1]?
    let q ← done[b - 1]?
    let total ← polyPlus p.steps q.steps 1
    some (s, ⟨total, p.selfs + q.selfs⟩)
  | .alt a b i j bound => do
    let (s, top) ← closedForm F s B bound
    let p ← done[a - 1]?
    let q ← done[b - 1]?
    let first ← polyPlus top p.steps (-1)
    let second ← polyPlus top q.steps (-1)
    let s ← shownClosed F all s B i first
    let s ← shownClosed F all s B j second
    some (s, ⟨top, Nat.max p.selfs q.selfs⟩)
  | .loop a count => do
    let m ← done[a - 1]?
    let count ← capped (constant count)
    let m ← repeated m count
    some (s, m)
  | .iter a counter i j bound => do
    let (s, top) ← closedForm F s B bound
    let s ← shownClosed F all s B i top
    let (s, k) ← normal F s (single counter)
    let left ← polyPlus top k (-1)
    let left ← polyPlus left [([], 1)] (-1)
    let s ← shown F all s j left
    let m ← done[a - 1]?
    let m ← repeated m top
    some (s, m)
  | .call g i j arguments bound => do
    let (G, clause) ← earlier.find? fun e => e.1.name = g
    if arguments.length = G.parameters.length then
      let (s, top) ← closedForm F s B bound
      let (s, forms) ← argumentForms F s arguments
      let (s, inside) ← placed s (G.parameters.zip forms) clause
      let left ← polyPlus top inside (-1)
      let s ← shown F all s i left
      let s ← shownClosed F all s B j top
      some (s, ⟨top, 0⟩)
    else none

def lowerMeasured (F : File) (all : Array Obligation) (earlier : Clauses) (B : Block) (s : Table)
    (done : Array Measure) : Shape → Option (Table × Measure)
  | .zero => some (s, ⟨[], 0⟩)
  | .one => some (s, ⟨[([], 1)], 0⟩)
  | .seq a b => do
    let p ← done[a - 1]?
    let q ← done[b - 1]?
    let total ← polyPlus p.steps q.steps 1
    some (s, ⟨total, 0⟩)
  | .alt a b i j bound => do
    let (s, top) ← closedForm F s B bound
    let p ← done[a - 1]?
    let q ← done[b - 1]?
    let first ← polyPlus p.steps top (-1)
    let second ← polyPlus q.steps top (-1)
    let s ← shownClosed F all s B i first
    let s ← shownClosed F all s B j second
    some (s, ⟨top, 0⟩)
  | .iter a counter i j bound => do
    let (s, top) ← closedForm F s B bound
    let s ← shownClosed F all s B i top
    let (s, k) ← normal F s (single counter)
    let left ← polyPlus k top (-1)
    let s ← shown F all s j left
    let m ← done[a - 1]?
    let m ← repeated m top
    some (s, m)
  | .call g i j arguments bound => do
    let (G, clause) ← earlier.find? fun e => e.1.name = g
    if arguments.length = G.parameters.length then
      let (s, top) ← closedForm F s B bound
      let (s, forms) ← argumentForms F s arguments
      let (s, inside) ← placed s (G.parameters.zip forms) clause
      let left ← polyPlus inside top (-1)
      let s ← shown F all s i left
      let s ← shownClosed F all s B j top
      some (s, ⟨top, 0⟩)
    else none
  | .loop _ _ => none
  | .self => none

def Shape.children : Shape → List Nat
  | .seq a b | .alt a b _ _ _ => [a, b]
  | .loop a _ | .iter a _ _ _ _ => [a]
  | _ => []

abbrev Weigh := Table → Array Measure → Shape → Option (Table × Measure)

def measureFrom (measure : Weigh) : List Shape → Table → Array Measure → Except Nat (Table × Array Measure)
  | [], s, done => .ok (s, done)
  | shape :: rest, s, done =>
    match measure s done shape with
    | some (s, m) => measureFrom measure rest s (done.push m)
    | none => .error (done.size + 1)

def firstReuse : List Shape → Nat → Std.HashSet Nat → Except Nat (Std.HashSet Nat)
  | [], _, used => .ok used
  | shape :: rest, n, used =>
    if shape.children.any used.contains then .error n else firstReuse rest (n + 1) (used.insertMany shape.children)

def allFrames (B : Block) (m : Measure) : Option Poly :=
  if B.depth = 0 then some m.steps else capped (polyScale B.depth m.steps)

def totalShown (F : File) (all : Array Obligation) (B : Block) (s : Table) (clause : Poly) (done : Array Measure) :
    Option Table := do
  let m ← done[B.body - 1]?
  let body ← allFrames B m
  let left ← polyPlus clause body (-1)
  let s ← shownClosed F all s B B.shown left
  if m.selfs ≤ 1 && (B.depth = 0 || m.steps.all fun t => t.1.isEmpty) then some s else none

def lowerTotalShown (F : File) (all : Array Obligation) (B : Block) (s : Table) (clause : Poly)
    (done : Array Measure) : Option Table := do
  let m ← done[B.body - 1]?
  let left ← polyPlus m.steps clause (-1)
  shownClosed F all s B B.shown left

def countBlock (F : File) (measure : Weigh) (total : Table → Poly → Array Measure → Option Table)
    (earlier : Clauses) (s : Table) (B : Block) :
    Except String (Table × Poly) :=
  match if earlier.any fun e => e.1.name = B.name then none else closedForm F s B B.clause with
  | none => .error "head"
  | some (s, clause) =>
    match firstReuse B.parts 1 ∅, measureFrom measure B.parts s #[] with
    | .error n, .error m => .error s!"part {Nat.min n m}"
    | .error n, _ => .error s!"part {n}"
    | _, .error n => .error s!"part {n}"
    | .ok used, .ok (s, done) =>
      match total s clause done with
      | some s =>
        if used.contains B.body || used.size + 1 ≠ B.parts.length then .error "total" else .ok (s, clause)
      | none => .error "total"

def countUpper (F : File) (all : Array Obligation) (earlier : Clauses) (s : Table) (B : Block) :
    Except String (Table × Poly) :=
  countBlock F (measured F all earlier B) (totalShown F all B) earlier s B

def countLower (F : File) (all : Array Obligation) (earlier : Clauses) (s : Table) (B : Block) :
    Except String (Table × Poly) :=
  countBlock F (lowerMeasured F all earlier B) (lowerTotalShown F all B) earlier s B

def countFrom (F : File) (all : Array Obligation) :
    List CostBlock → Clauses → Clauses → Table → Option (Name × String)
  | [], _, _, _ => none
  | .upper B :: rest, uppers, lowers, s =>
    match countUpper F all uppers s B with
    | .error place => some (B.name, place)
    | .ok (s, clause) => countFrom F all rest ((B, clause) :: uppers) lowers s
  | .lower B :: rest, uppers, lowers, s =>
    match countLower F all lowers s B with
    | .error place => some (B.name, place)
    | .ok (s, clause) => countFrom F all rest uppers ((B, clause) :: lowers) s

def countFault (F : File) : Option (Name × String) := countFrom F F.obligations.toArray F.costs [] [] {}

end RulSem.CrossChecker
