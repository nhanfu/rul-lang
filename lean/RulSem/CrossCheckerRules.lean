import Std.Data.HashMap

namespace RulSem.CrossChecker

abbrev Name := String

structure Lin where
  terms : List (Name × Int)
  const : Int
  deriving DecidableEq, Inhabited, Hashable

def number (c : Int) : Lin := ⟨[], c⟩

def single (x : Name) : Lin := ⟨[(x, 1)], 0⟩

def merge : List (Name × Int) → List (Name × Int) → List (Name × Int)
  | [], q => q
  | p, [] => p
  | (x, a) :: p, (y, b) :: q =>
    if x = y then
      if a + b = 0 then merge p q else (x, a + b) :: merge p q
    else if x < y then (x, a) :: merge p ((y, b) :: q)
    else (y, b) :: merge ((x, a) :: p) q
termination_by p q => p.length + q.length

def scaled (c : Int) (f : Lin) : Lin :=
  if c = 0 then number 0 else ⟨f.terms.map fun t => (t.1, c * t.2), c * f.const⟩

def add (f g : Lin) : Lin := ⟨merge f.terms g.terms, f.const + g.const⟩

def sub (f g : Lin) : Lin := add f (scaled (-1) g)

def negated (f : Lin) : Lin := sub (number (-1)) f

def Lin.names (f : Lin) : List Name := f.terms.map (·.1)

def factorOf (f : Lin) (x : Name) : Int := ((f.terms.filter fun t => t.1 = x).map (·.2)).sum

def without (f : Lin) (x : Name) : Lin := ⟨f.terms.filter fun t => ¬ t.1 = x, f.const⟩

def replaced (f : Lin) (x : Name) (new : Lin) : Lin := add (without f x) (scaled (factorOf f x) new)

inductive Meaning where
  | app (function : Name) (argument : Lin)
  | mono (left right : Name)
  | cell (region : Name) (version : Nat) (index : Lin)
  | rapp (region : Name) (version count : Nat)
  | ilog2 (argument : Lin)
  | min (left right : Lin)
  deriving DecidableEq

structure Decl where
  name : Name
  meaning : Meaning

structure Spec where
  name : Name
  c1 : Int
  c2 : Int
  c0 : Int
  v0 : Int
  v1 : Int
  deriving DecidableEq

structure Store where
  region : Name
  before : Nat
  index : Lin
  value : Lin

inductive Tag where
  | req | inv | guard | ssa | cell | ens | law
  deriving DecidableEq

inductive Rule where
  | r1 (cert : List Nat)
  | r2 (i j : Nat) (k : Int) (body : Nat)
  | r12 (i j : Nat) (k : Int) (body : Nat)
  | r3 (x : Name) (base step : Nat)
  | r3pair (x : Name) (partner : Lin) (base step partnerBase partnerStep : Nat)
  | r4 (x : Name) (bound : Lin) (body : Nat)
  | r5 (split : Lin) (first second : Nat)
  | r9base (a : Name) (cert : List Nat)
  | r9equal (a b : Name) (i j : Int) (cert : List Nat)
  | r9step (a b c : Name) (cert : List Nat)
  | r11 (x : Name) (body : Nat) (value : Lin)
  | r13 (k : Int) (root : Lin)
  | r14 (case direction : Nat) (old new : Name)
  | r15 (direction : Nat) (sum : Name)
  | r16 (i j : Int) (cert : List Nat)
  | r17min (left : Bool) (direction : Nat) (m : Name)
  | r17nonneg (l : Name)
  | r17power (above : Bool) (l p : Name)

structure Obligation where
  line : Nat
  text : List String
  hyps : List (Tag × Lin)
  goal : Lin
  rule : Rule

inductive Shape where
  | zero
  | one
  | self
  | seq (first second : Nat)
  | alt (first second shownFirst shownSecond : Nat) (bound : Lin)
  | loop (body count : Nat)
  | iter (body : Nat) (counter : Name) (shownStart shownStep : Nat) (bound : Lin)
  | call (function : Name) (shownClause shownBound : Nat) (arguments : List Lin) (bound : Lin)

structure Block where
  name : Name
  depth : Nat
  parameters : List Name
  clause : Lin
  parts : List Shape
  body : Nat
  shown : Nat

inductive CostBlock where
  | upper (block : Block)
  | lower (block : Block)

def CostBlock.upper? : CostBlock → Option Block
  | .upper B => some B
  | .lower _ => none

def CostBlock.lower? : CostBlock → Option Block
  | .upper _ => none
  | .lower B => some B

structure File where
  specs : List Spec
  decls : List Decl
  stores : List Store
  obligations : List Obligation
  costs : List CostBlock

def File.blocks (F : File) : List Block := F.costs.filterMap CostBlock.upper?

def File.lowers (F : File) : List Block := F.costs.filterMap CostBlock.lower?

def Obligation.facts (o : Obligation) : List Lin := o.hyps.map (·.2)

def Obligation.needed (o : Obligation) : List Lin := (o.hyps.filter fun h => h.1 ≠ .law).map (·.2)

def Obligation.given (o : Obligation) : List Lin := (o.hyps.filter fun h => h.1 ≠ .cell ∧ h.1 ≠ .law).map (·.2)

def Rule.scope : Rule → Option (Name × Option Lin)
  | .r3 x _ _ => some (x, none)
  | .r3pair x _ _ _ _ _ => some (x, none)
  | .r4 x bound _ => some (x, some bound)
  | _ => none

namespace File

def meaning? (F : File) (x : Name) : Option Meaning :=
  (F.decls.find? fun d => d.name = x).map (·.meaning)

def store? (F : File) (region : Name) (before : Nat) : Option Store :=
  F.stores.find? fun s => s.region = region ∧ s.before = before

def maker? (F : File) (region : Name) : Nat → Option Store
  | 0 => none
  | before + 1 => F.store? region before

def spec? (F : File) (f : Name) : Option Spec := F.specs.find? fun s => s.name = f

def named? (F : File) (p : Meaning → Bool) : Option Name :=
  (F.decls.find? fun d => p d.meaning).map (·.name)

def product? (F : File) (x y : Name) : Option Name :=
  F.named? fun m => m = .mono x y ∨ m = .mono y x

def app? (F : File) (x : Name) : Option (Name × Lin) :=
  match F.meaning? x with
  | some (.app f argument) => some (f, argument)
  | _ => none

def isMono (F : File) (x : Name) : Bool :=
  match F.meaning? x with
  | some (.mono _ _) => true
  | _ => false

end File

inductive Node where
  | name (x : Name)
  | state (region : Name) (version : Nat)
  deriving DecidableEq, Hashable

def Meaning.uses : Meaning → List Node
  | .app _ argument => argument.names.map .name
  | .mono a b => [.name a, .name b]
  | .cell region version index => .state region version :: index.names.map .name
  | .rapp region version _ => [.state region version]
  | .ilog2 argument => argument.names.map .name
  | .min left right => (left.names ++ right.names).map .name

def Store.uses (s : Store) : List Node :=
  .state s.region s.before :: (s.index.names ++ s.value.names).map .name

def File.uses (F : File) : Node → List Node
  | .name x => ((F.meaning? x).map Meaning.uses).getD []
  | .state region version => ((F.maker? region version).map Store.uses).getD []

def File.nodes (F : File) : List Node :=
  F.decls.map (fun d => .name d.name) ++ F.stores.map fun s => .state s.region (s.before + 1)

def File.size (F : File) : Nat := F.decls.length + F.stores.length + 2

def rankFrom (F : File) : Nat → Std.HashMap Node Nat → Node → Std.HashMap Node Nat
  | 0, table, _ => table
  | fuel + 1, table, node =>
    if table.contains node then table
    else
      let next := (F.uses node).foldl (rankFrom F fuel) (table.insert node 0)
      next.insert node (1 + (F.uses node).foldl (fun top other => Nat.max top (next.getD other 0)) 0)

def File.ranks (F : File) : Std.HashMap Node Nat := F.nodes.foldl (rankFrom F F.size) ∅

def ordered (F : File) (rank : Node → Nat) : Bool :=
  (F.decls.all fun d => d.meaning.uses.all fun n => rank n < rank (.name d.name)) &&
  F.stores.all fun s => s.uses.all fun n => rank n < rank (.state s.region (s.before + 1))

def declaredTogether (F : File) : Bool :=
  let table := F.ranks
  decide (F.decls.map (·.name)).Nodup &&
  decide (F.specs.map (·.name)).Nodup &&
  decide (F.stores.map fun s => (s.region, s.before)).Nodup &&
  ordered F fun n => table.getD n 0

def reachFrom (F : File) : Nat → Std.HashMap Node Bool → Node → Std.HashMap Node Bool
  | 0, table, _ => table
  | fuel + 1, table, node =>
    if table.contains node then table
    else
      let next := (F.uses node).foldl (reachFrom F fuel) (table.insert node false)
      next.insert node ((F.uses node).any fun other => next.getD other false)

def File.reach (F : File) (x : Name) : Std.HashMap Node Bool :=
  F.nodes.foldl (reachFrom F F.size) ((∅ : Std.HashMap Node Bool).insert (.name x) true)

def closed (F : File) (x : Name) (depends : Node → Bool) : Bool :=
  (F.meaning? x).isNone && depends (.name x) &&
  (F.decls.all fun d => !d.meaning.uses.any depends || depends (.name d.name)) &&
  F.stores.all fun s => !s.uses.any depends || depends (.state s.region (s.before + 1))

def free (depends : Node → Bool) (f : Lin) : Bool := f.names.all fun y => !depends (.name y)

def numberLimit : Int := 16777216
def scaleLimit : Int := 268435456
def argumentLimit : Int := 1024
def entryLimit : Nat := 1024

def within (limit c : Int) : Bool := decide (-limit ≤ c ∧ c ≤ limit)

def divisor (f : Lin) : Nat :=
  let d := f.terms.foldr (fun t d => Nat.gcd t.2.natAbs d) 0
  if d = 0 then 1 else d

def tightened (f : Lin) : Lin :=
  let d : Int := divisor f
  ⟨f.terms.map fun t => (t.1, t.2 / d), f.const / d⟩

def combined : List Nat → List Lin → Lin
  | c :: cs, f :: fs => add (scaled c f) (combined cs fs)
  | _, _ => number 0

def contradiction (cert : List Nat) (atoms : List Lin) : Bool :=
  cert.length = atoms.length &&
    (let total := combined cert atoms
     total.terms.isEmpty && total.const < 0)

def certified (o : Obligation) (cert : List Nat) (extra last : List Lin) : Bool :=
  contradiction cert (o.facts.map tightened ++ extra ++ [tightened (negated o.goal)] ++ last)

def timesTerm (F : File) (x : Name) (a : Int) (rest : Int) : List (Name × Int) → Option Lin
  | [] => some (scaled (a * rest) (single x))
  | (y, b) :: q => do
    let m ← F.product? x y
    let tail ← timesTerm F x a rest q
    pure (add (scaled (a * b) (single m)) tail)

def times (F : File) (g : Lin) (rest : Int) : List (Name × Int) → Option Lin
  | [] => some (scaled rest g)
  | (x, a) :: p => do
    let head ← timesTerm F x a g.const g.terms
    let tail ← times F g rest p
    pure (add head tail)

def product (F : File) (f g : Lin) (scale : Int) : Option Lin :=
  if within scaleLimit (scale * f.const) && f.terms.all fun t => within scaleLimit (scale * t.2) then
    times F g f.const f.terms
  else none

def hypAt (o : Obligation) (i : Int) : Option Lin :=
  if 1 ≤ i then o.facts[(i - 1).toNat]? else none

def equality (o : Obligation) (i j : Int) : Option Lin := do
  let x ← hypAt o i
  let y ← hypAt o j
  if add x y = number 0 then some x else none

def pivot (x : Lin) : Option (Name × Lin) :=
  (x.terms.find? fun t => t.2 = 1).map fun t => (t.1, sub (single t.1) x)

def imageTerm (F : File) (x : Name) (new : Lin) (y : Name) (c : Int) : Option Lin :=
  if y = x then some (scaled c new)
  else
    match F.meaning? y with
    | some (.mono a b) =>
      if a = x ∨ b = x then
        (product F (if a = x then new else single a) (if b = x then new else single b) c).map (scaled c)
      else some (scaled c (single y))
    | _ => some (scaled c (single y))

def mapped (term : Name → Int → Option Lin) (rest : Int) : List (Name × Int) → Option Lin
  | [] => some (number rest)
  | (y, c) :: p => do
    let head ← term y c
    let tail ← mapped term rest p
    pure (add head tail)

def image (F : File) (x : Name) (new : Lin) (f : Lin) : Option Lin :=
  mapped (imageTerm F x new) f.const f.terms

structure Done where
  all : Array (Obligation × Bool)
  reads : List Obligation
  goals : Std.HashMap Lin (List Nat)

def Done.accepted? (done : Done) (i : Nat) : Option Obligation :=
  if i = 0 then none
  else
    match done.all[i - 1]? with
    | some (o, true) => some o
    | _ => none

def Done.body? (done : Done) (i : Nat) : Option Obligation := do
  let o ← done.accepted? i
  if o.rule.scope.isNone then some o else none

def inherited (o body : Obligation) : Bool := body.needed.all o.facts.contains

def inheritedOrImage (F : File) (o body : Obligation) (x : Lin) : Bool :=
  let missing := body.needed.filter fun h => !o.facts.contains h
  missing.isEmpty ||
    match pivot x with
    | none => false
    | some (a, new) =>
      let images := o.facts.map (image F a new)
      missing.all fun h => images.contains (some h)

def exactly (body : Obligation) (allowed : List Lin) : Bool :=
  body.needed.all allowed.contains && allowed.all body.facts.contains

def judgeR1 (o : Obligation) (cert : List Nat) : Bool := certified o cert [] []

def judgeR2 (F : File) (done : Done) (o : Obligation) (i j : Nat) (k : Int) (b : Nat) : Bool :=
  match equality o i j, done.body? b with
  | some x, some body =>
    sub (sub o.goal body.goal) (scaled k x) = number 0 && inheritedOrImage F o body x
  | _, _ => false

def judgeR12 (F : File) (done : Done) (o : Obligation) (i j : Nat) (k : Int) (b : Nat) : Bool :=
  match equality o i j, done.body? b with
  | some x, some body =>
    match pivot x with
    | none => false
    | some (a, new) =>
      match image F a new o.goal with
      | none => false
      | some goal => sub (sub goal body.goal) (scaled k x) = number 0 && inheritedOrImage F o body x
  | _, _ => false

def judgeR3 (F : File) (done : Done) (o : Obligation) (x : Name) (b s : Nat) : Bool :=
  let table := F.reach x
  let depends := fun n => table.getD n false
  closed F x depends && o.facts.all (free depends) && free depends (without o.goal x) &&
    match done.body? b, done.body? s with
    | some base, some step =>
      base.goal = without o.goal x && step.goal = add o.goal (number (factorOf o.goal x)) &&
        inherited o base && exactly step (o.goal :: single x :: o.facts)
    | _, _ => false

def onlyThroughApps (F : File) (x : Name) (depends : Node → Bool) (f : Lin) : Bool :=
  f.names.all fun y =>
    match F.app? y with
    | some (_, argument) => argument.names.all fun z => z = x || !depends (.name z)
    | none => y = x || !depends (.name y)

def substTerm (F : File) (x : Name) (new : Lin) (y : Name) (c : Int) : Option Lin :=
  if y = x then some (scaled c new)
  else
    match F.app? y with
    | some (f, argument) =>
      if factorOf argument x = 0 then some (scaled c (single y))
      else if argument.names.any fun z => (F.app? z).isSome then none
      else (F.named? fun m => m = .app f (replaced argument x new)).map fun z => scaled c (single z)
    | none => some (scaled c (single y))

def substituted (F : File) (x : Name) (new f : Lin) : Option Lin :=
  mapped (substTerm F x new) f.const f.terms

def judgeR3pair (F : File) (done : Done) (o : Obligation) (x : Name) (partner : Lin) (b s pb ps : Nat) : Bool :=
  let table := F.reach x
  let depends := fun n => table.getD n false
  let next := add (single x) (number 1)
  closed F x depends && o.facts.all (free depends) &&
    onlyThroughApps F x depends o.goal && onlyThroughApps F x depends partner &&
    match done.body? b, done.body? s, done.body? pb, done.body? ps with
    | some base, some step, some partnerBase, some partnerStep =>
      let allowed := o.goal :: partner :: single x :: o.facts
      some base.goal = substituted F x (number 0) o.goal &&
        some partnerBase.goal = substituted F x (number 0) partner &&
        some step.goal = substituted F x next o.goal &&
        some partnerStep.goal = substituted F x next partner &&
        inherited o base && inherited o partnerBase &&
        exactly step allowed && exactly partnerStep allowed
    | _, _, _, _ => false

def judgeR4 (F : File) (done : Done) (o : Obligation) (x : Name) (bound : Lin) (b : Nat) : Bool :=
  let table := F.reach x
  let depends := fun n => table.getD n false
  closed F x depends && o.facts.all (free depends) && free depends bound &&
    match done.body? b with
    | some body =>
      body.goal = o.goal && exactly body (single x :: sub (sub bound (number 1)) (single x) :: o.facts)
    | none => false

def splitChild (o body : Obligation) (fact : Lin) : Bool :=
  body.goal = o.goal && body.hyps.all fun h => h.1 = .cell || h.1 = .law || h.2 = fact || o.facts.contains h.2

def judgeR5 (done : Done) (o : Obligation) (split : Lin) (a b : Nat) : Bool :=
  match done.body? a, done.body? b with
  | some first, some second => splitChild o first split && splitChild o second (negated split)
  | _, _ => false

def Spec.pair (s : Spec) : Nat → Option (Int × Int)
  | 0 => some (s.v0, s.v1)
  | n + 1 => do
    let (a, b) ← s.pair n
    let c := s.c1 * b + s.c2 * a + s.c0
    if within numberLimit c then some (b, c) else none

def Spec.value (s : Spec) (c : Int) : Option Int :=
  if c < 0 ∨ argumentLimit < c then none
  else
    match c.toNat with
    | 0 => some s.v0
    | n + 1 => (s.pair n).map (·.2)

def valueFacts (F : File) (y : Name) (f : Name) (argument : Lin) : Option (List Lin) := do
  let s ← F.spec? f
  if argument.terms = [] then
    let v ← s.value argument.const
    some [sub (single y) (number v), sub (number v) (single y)]
  else none

def baseFacts (F : File) : List Name → Option (List Lin)
  | [] => some []
  | y :: ys => do
    let tail ← baseFacts F ys
    match F.app? y with
    | some (f, argument) => do
      let head ← valueFacts F y f argument
      some (head ++ tail)
    | none => some tail

def judgeR9base (F : File) (o : Obligation) (a : Name) (cert : List Nat) : Bool :=
  (F.app? a).isSome && o.goal.names.contains a &&
    match baseFacts F o.goal.names with
    | some facts => certified o cert facts []
    | none => false

def equalFacts (F : File) (o : Obligation) (a b : Name) (i j : Int) : Option (List Lin) := do
  let (f, p) ← F.app? a
  let (g, q) ← F.app? b
  let x ← equality o i j
  if f = g ∧ x = sub p q then
    let facts := [sub (single a) (single b), sub (single b) (single a)]
    if q.terms = [] then
      let more ← valueFacts F b g q
      some (facts ++ more)
    else some facts
  else none

def judgeR9equal (F : File) (o : Obligation) (a b : Name) (i j : Int) (cert : List Nat) : Bool :=
  match equalFacts F o a b i j with
  | some facts => certified o cert facts []
  | none => false

def stepFacts (F : File) (o : Obligation) (a b c : Name) : Option (List Lin) := do
  let (f, p) ← F.app? a
  let (g, q) ← F.app? b
  let (h, l) ← F.app? c
  let s ← F.spec? h
  if f = h ∧ g = h ∧ q = add l (number 1) ∧ p = add l (number 2) ∧ l ∈ o.facts then
    let e := sub (sub (sub (single a) (scaled s.c1 (single b))) (scaled s.c2 (single c))) (number s.c0)
    some [e, scaled (-1) e]
  else none

def judgeR9step (F : File) (o : Obligation) (a b c : Name) (cert : List Nat) : Bool :=
  match stepFacts F o a b c with
  | some facts => certified o cert facts []
  | none => false

def judgeR11 (F : File) (done : Done) (o : Obligation) (x : Name) (b : Nat) (value : Lin) : Bool :=
  match done.accepted? b with
  | none => false
  | some body =>
    match body.rule.scope with
    | none => false
    | some (y, bound) =>
      let table := F.reach x
      let depends := fun n => table.getD n false
      y = x && closed F x depends && !value.names.contains x &&
        (value.names.all fun z => !(F.app? z).isSome && !F.isMono z) &&
        o.facts.contains value &&
        (match bound with
          | none => true
          | some hi => o.facts.contains (sub (sub hi (number 1)) value)) &&
        inherited o body && onlyThroughApps F x depends body.goal &&
        (body.goal.names.all fun z =>
          match F.app? z with
          | some (_, argument) => factorOf argument x = 0 || argument.names.all fun u => !F.isMono u
          | none => true) &&
        some o.goal = substituted F x value body.goal

def judgeR13 (F : File) (o : Obligation) (k : Int) (root : Lin) : Bool :=
  decide (0 ≤ k) &&
    match product F root root (-1) with
    | some square => sub o.goal square = number k
    | none => false

def caseFacts (case : Nat) (place index : Lin) : List Lin :=
  if index.terms = [] then []
  else if case = 0 then [sub (sub index place) (number 1)]
  else if case = 1 then [sub (sub place index) (number 1)]
  else [sub place index, sub index place]

def constantCase (case : Nat) (place index : Lin) : Bool :=
  if index.terms = [] then
    place.terms = [] &&
      case = (if place.const < index.const then 0 else if index.const < place.const then 1 else 2)
  else true

def directed (direction : Nat) (claim : Lin) : Lin := if direction = 0 then claim else scaled (-1) claim

structure ReadPair where
  place : Lin
  store : Store

def readPair (F : File) (old new : Name) : Option ReadPair :=
  match F.meaning? old, F.meaning? new with
  | some (.cell region before place), some (.cell region' after place') =>
    if region = region' ∧ place = place' ∧ after = before + 1 then
      (F.store? region before).map fun s => ⟨place, s⟩
    else none
  | _, _ => none

def judgeR14 (F : File) (o : Obligation) (case direction : Nat) (old new : Name) : Bool :=
  match readPair F old new with
  | none => false
  | some r =>
    decide (case ≤ 2) && constantCase case r.place r.store.index &&
      (caseFacts case r.place r.store.index).all o.facts.contains &&
      o.goal = directed direction (sub (single new) (if case = 2 then r.store.value else single old))

def sumOfReads (F : File) (region : Name) (version : Nat) : Nat → Option Lin
  | 0 => some (number 0)
  | n + 1 => do
    let before ← sumOfReads F region version n
    let read ← F.named? fun m => m = .cell region version (number n)
    some (add before (single read))

def judgeR15 (F : File) (o : Obligation) (direction : Nat) (sum : Name) : Bool :=
  match F.meaning? sum with
  | some (.rapp region version count) =>
    match sumOfReads F region version count with
    | some total => o.goal = directed direction (sub (single sum) total)
    | none => false
  | _ => false

def productOfHyps (F : File) (o : Obligation) (i j : Int) (cert : List Nat) : Option Lin := do
  let p ← hypAt o i
  let q ← hypAt o j
  if cert.length = o.hyps.length + 2 then product F p q (cert.getLastD 0) else none

def judgeR16 (F : File) (o : Obligation) (i j : Int) (cert : List Nat) : Bool :=
  match productOfHyps F o i j cert with
  | some p => certified o cert [] [p]
  | none => false

def judgeR17min (F : File) (o : Obligation) (left : Bool) (direction : Nat) (m : Name) : Bool :=
  match F.meaning? m with
  | some (.min a b) =>
    let same := if left then a else b
    let other := if left then b else a
    o.facts.contains (sub other same) &&
      o.goal = if direction = 0 then sub (single m) same else sub same (single m)
  | _ => false

def judgeR17nonneg (F : File) (o : Obligation) (l : Name) : Bool :=
  match F.meaning? l with
  | some (.ilog2 n) => o.facts.contains (sub n (number 1)) && o.goal = single l
  | _ => false

def judgeR17power (F : File) (o : Obligation) (above : Bool) (l p : Name) : Bool :=
  match F.meaning? l, F.app? p with
  | some (.ilog2 n), some (f, argument) =>
    F.spec? f = some ⟨f, 2, 0, 0, 1, 2⟩ && argument = add (single l) (number (if above then 1 else 0)) &&
      o.facts.contains (sub n (number 1)) &&
      o.goal = if above then negated (sub n (single p)) else sub n (single p)
  | _, _ => false

def overEntries (F : File) (o : Obligation) : Bool :=
  match o.rule with
  | .r16 i j cert =>
    match hypAt o i, hypAt o j, productOfHyps F o i j cert with
    | some p, some q, some _ =>
      entryLimit < (o.facts.map (·.terms.length)).sum + o.goal.terms.length +
        ((p.terms.length + 1) * (q.terms.length + 1) - 1)
    | _, _, _ => false
  | _ => false

def judge (F : File) (done : Done) (o : Obligation) : Bool :=
  match o.rule with
  | .r1 cert => judgeR1 o cert
  | .r2 i j k b => judgeR2 F done o i j k b
  | .r12 i j k b => judgeR12 F done o i j k b
  | .r3 x b s => judgeR3 F done o x b s
  | .r3pair x partner b s pb ps => judgeR3pair F done o x partner b s pb ps
  | .r4 x bound b => judgeR4 F done o x bound b
  | .r5 split a b => judgeR5 done o split a b
  | .r9base a cert => judgeR9base F o a cert
  | .r9equal a b i j cert => judgeR9equal F o a b i j cert
  | .r9step a b c cert => judgeR9step F o a b c cert
  | .r11 x b value => judgeR11 F done o x b value
  | .r13 k root => judgeR13 F o k root
  | .r14 case direction old new => judgeR14 F o case direction old new
  | .r15 direction sum => judgeR15 F o direction sum
  | .r16 i j cert => judgeR16 F o i j cert
  | .r17min left direction m => judgeR17min F o left direction m
  | .r17nonneg l => judgeR17nonneg F o l
  | .r17power above l p => judgeR17power F o above l p

def supports (F : File) (o read : Obligation) : Bool :=
  match read.rule with
  | .r14 case _ old new =>
    match readPair F old new with
    | some r => (caseFacts case r.place r.store.index).all o.facts.contains
    | none => false
  | .r15 _ _ => true
  | _ => false

def cellsSupported (F : File) (done : Done) (o : Obligation) : Bool :=
  o.hyps.all fun h => h.1 ≠ .cell || done.reads.any fun read => read.goal = h.2 && supports F o read

def shows (done : Done) (usable : List Lin) (f : Lin) (i : Nat) : Bool :=
  match done.body? i with
  | some other => other.goal = f && other.facts.all usable.contains
  | none => false

def lawsFrom (done : Done) : List (Tag × Lin) → List Lin → Bool
  | [], _ => true
  | (tag, f) :: rest, usable =>
    if tag = .law then (done.goals.getD f []).any (shows done usable f) && lawsFrom done rest (f :: usable)
    else lawsFrom done rest usable

def lawsSupported (done : Done) (o : Obligation) : Bool := lawsFrom done o.hyps o.given

def Rule.isRead : Rule → Bool
  | .r14 .. => true
  | .r15 .. => true
  | _ => false

def Done.next (done : Done) (o : Obligation) (good : Bool) : Done :=
  ⟨done.all.push (o, good), if good && o.rule.isRead then o :: done.reads else done.reads,
    if good then done.goals.insert o.goal ((done.all.size + 1) :: done.goals.getD o.goal []) else done.goals⟩

def runFrom (F : File) : List Obligation → Done → Except Nat Done
  | [], done => .ok done
  | o :: rest, done =>
    if overEntries F o then .error o.line
    else runFrom F rest (done.next o (judge F done o && cellsSupported F done o && lawsSupported done o))

def run (F : File) : Except Nat Done := runFrom F F.obligations ⟨#[], [], ∅⟩

end RulSem.CrossChecker
