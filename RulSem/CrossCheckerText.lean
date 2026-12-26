import RulSem.CrossCheckerRules

namespace RulSem.CrossChecker

inductive Fault where
  | malformed
  | limit
  deriving DecidableEq

abbrev Read := Except Fault

def form (condition : Bool) : Read Unit := if condition then .ok () else .error .malformed

def below (condition : Bool) : Read Unit := if condition then .ok () else .error .limit

def isNat (w : List Char) : Bool :=
  match w with
  | [] => false
  | ['0'] => true
  | c :: rest => c != '0' && c.isDigit && rest.all Char.isDigit

def valueOf (w : List Char) : Nat := w.foldl (fun n c => 10 * n + (c.toNat - 48)) 0

def readNat (w : String) : Read Nat := do
  let cs := w.toList
  form (isNat cs)
  below (cs.length ≤ 9)
  below (valueOf cs ≤ 16777216)
  pure (valueOf cs)

def readInt (w : String) : Read Int := do
  match w.toList with
  | '-' :: cs =>
    form (isNat cs && cs != ['0'])
    below (cs.length ≤ 8)
    below (valueOf cs ≤ 16777216)
    pure (-(valueOf cs : Int))
  | _ => pure (Int.ofNat (← readNat w))

def nameStart (c : Char) : Bool := c.isAlpha || c == '_' || c == '$' || c == '#'

def isName (w : String) : Bool :=
  match w.toList with
  | [] => false
  | c :: rest => nameStart c && rest.all fun d => nameStart d || d.isDigit

def readName (w : String) : Read Name := do
  form (isName w)
  pure w

def splitWords (s : String) : List String := s.splitOn " "

def readTerms : List String → Option Name → Nat → Read Lin
  | [], _, _ => pure (number 0)
  | w :: rest, last, count => do
    if w.contains '*' then
      let factor := (w.takeWhile (· != '*')).toString
      let c ← readInt factor
      form (c != 0)
      let x ← readName (w.drop (factor.length + 1)).toString
      form (match last with
        | none => true
        | some y => decide (y < x))
      below (count < 15)
      let tail ← readTerms rest (some x) (count + 1)
      pure ⟨(x, c) :: tail.terms, tail.const⟩
    else
      form rest.isEmpty
      let c ← readInt w
      form (c != 0)
      pure (number c)

def readLin (words : List String) : Read Lin := do
  form (!words.isEmpty)
  if words = ["0"] then pure (number 0) else readTerms words none 0

structure Reader where
  specs : Array Spec := #[]
  sources : Array Spec := #[]
  decls : Array Decl := #[]
  stores : Array Store := #[]
  obligations : Array Obligation := #[]
  apps : Nat := 0
  monos : Nat := 0
  cells : Nat := 0
  rapps : Nat := 0
  certificate : Nat := 0

def Reader.file (r : Reader) : File :=
  ⟨r.specs.toList, r.decls.toList, r.stores.toList, r.obligations.toList⟩

def Reader.sourcesComplete (r : Reader) : Read Unit := form (r.sources.size == r.specs.size)

def readEquation : List String → Read Spec
  | [name, c1, c2, c0, v0, v1] => do
    pure ⟨← readName name, ← readInt c1, ← readInt c2, ← readInt c0, ← readInt v0, ← readInt v1⟩
  | _ => .error .malformed

def Meaning.kind : Meaning → Nat
  | .app .. => 0
  | .mono .. => 1
  | .rapp .. => 2
  | .cell .. => 3

def Reader.declare (r : Reader) (name : Name) (meaning : Meaning) : Read Reader := do
  form (!r.decls.any fun d => d.name == name && d.meaning.kind == meaning.kind)
  pure { r with decls := r.decls.push ⟨name, meaning⟩ }

def readSpec (r : Reader) (words : List String) : Read Reader := do
  let s ← readEquation words
  form r.sources.isEmpty
  form (!r.specs.any fun t => t.name == s.name)
  pure { r with specs := r.specs.push s }

def readSource (r : Reader) (words : List String) : Read Reader := do
  let s ← readEquation words
  form (r.specs[r.sources.size]? = some s)
  pure { r with sources := r.sources.push s }

def readApp (r : Reader) : List String → Read Reader
  | name :: function :: word :: rest => do
    let name ← readName name
    let function ← readName function
    let argument ← readLin (word :: rest)
    form (r.specs.any fun s => s.name == function)
    let r ← r.declare name (.app function argument)
    pure { r with apps := r.apps + 1 }
  | _ => .error .malformed

def readMono (r : Reader) : List String → Read Reader
  | [name, a, b] => do
    let name ← readName name
    let a ← readName a
    let b ← readName b
    form (name == "mono$" ++ toString a.length ++ "$" ++ a ++ "$" ++ b)
    let r ← r.declare name (.mono a b)
    pure { r with monos := r.monos + 1 }
  | _ => .error .malformed

def readCell (r : Reader) : List String → Read Reader
  | name :: region :: version :: word :: rest => do
    let name ← readName name
    let region ← readName region
    let version ← readNat version
    let index ← readLin (word :: rest)
    form r.stores.isEmpty
    let r ← r.declare name (.cell region version index)
    pure { r with cells := r.cells + 1 }
  | _ => .error .malformed

def readRapp (r : Reader) : List String → Read Reader
  | [name, region, version, count] => do
    let name ← readName name
    let region ← readName region
    let version ← readNat version
    let count ← readNat count
    form (count ≤ 16)
    let r ← r.declare name (.rapp region version count)
    pure { r with rapps := r.rapps + 1 }
  | _ => .error .malformed

def readStore (r : Reader) : List String → Read Reader
  | region :: before :: after :: index :: word :: rest => do
    let region ← readName region
    let before ← readNat before
    let after ← readNat after
    let index ← if isName index then pure (single index) else (fun n => number (Int.ofNat n)) <$> readNat index
    let value ← readLin (word :: rest)
    form (after == before + 1)
    form (!r.stores.any fun s => s.region == region && s.before == before)
    pure { r with stores := r.stores.push ⟨region, before, index, value⟩ }
  | _ => .error .malformed

def readDecl (r : Reader) (kind : String) (words : List String) : Read Reader := do
  form (["spec", "src", "app", "mono", "rapp", "cell", "store"].contains kind)
  form r.obligations.isEmpty
  match kind with
  | "spec" =>
    below (r.specs.size < 8)
    readSpec r words
  | "src" => readSource r words
  | "app" =>
    below (r.apps < 256)
    r.sourcesComplete
    readApp r words
  | "mono" =>
    below (r.monos < 64)
    r.sourcesComplete
    readMono r words
  | "rapp" =>
    below (r.rapps < 32)
    r.sourcesComplete
    readRapp r words
  | "cell" =>
    below (r.cells < 64)
    r.sourcesComplete
    readCell r words
  | _ =>
    below (r.stores.size < 32)
    r.sourcesComplete
    readStore r words

def readTag : String → Read Tag
  | "req" => pure .req
  | "inv" => pure .inv
  | "guard" => pure .guard
  | "ssa" => pure .ssa
  | "cell" => pure .cell
  | "ens" => pure .ens
  | _ => .error .malformed

def readNumbers (words : List String) : Read (List Nat) := words.mapM readNat

def readR9 (words : List String) : Read Rule := do
  let names := words.takeWhile isName
  let rest := words.drop names.length
  match names, rest with
  | [a], _ => pure (.r9base a (← readNumbers rest))
  | [a, b], i :: j :: cert => do
    let i ← readInt i
    let j ← readInt j
    pure (.r9equal a b i j (← readNumbers cert))
  | [a, b, c], _ => pure (.r9step a b c (← readNumbers rest))
  | _, _ => .error .malformed

def readRule (r : Reader) (pair : Option Lin) (words : List String) : Read Rule := do
  match words, pair with
  | ["R3", x, b, s], none => pure (.r3 (← readName x) (← readNat b) (← readNat s))
  | ["R3", x, b, s, pb, ps], some partner =>
    pure (.r3pair (← readName x) partner (← readNat b) (← readNat s) (← readNat pb) (← readNat ps))
  | "R1" :: cert, _ => pure (.r1 (← readNumbers cert))
  | ["R2", i, j, k, b], _ => pure (.r2 (← readNat i) (← readNat j) (← readInt k) (← readNat b))
  | ["R12", i, j, k, b], _ => pure (.r12 (← readNat i) (← readNat j) (← readInt k) (← readNat b))
  | "R4" :: x :: w :: rest, _ => do
    form (!rest.isEmpty)
    let x ← readName x
    let bound ← readLin (w :: rest).dropLast
    pure (.r4 x bound (← readNat (rest.getLastD "")))
  | "R5" :: rest, _ => do
    let n := rest.length - 2
    let split ← readLin (rest.take n)
    match rest.drop n with
    | [a, b] => pure (.r5 split (← readNat a) (← readNat b))
    | _ => .error .malformed
  | "R9" :: rest, _ => readR9 rest
  | "R11" :: x :: b :: rest, _ => pure (.r11 (← readName x) (← readNat b) (← readLin rest))
  | "R13" :: k :: rest, _ => pure (.r13 (← readInt k) (← readLin rest))
  | ["R14", case, direction, old, new], _ => do
    let case ← readNat case
    let direction ← readNat direction
    form (case ≤ 2)
    form (direction ≤ 1)
    let old ← readName old
    let new ← readName new
    let isCell := fun x => r.decls.any fun d => d.name == x && d.meaning.kind == 3
    form (isCell old && isCell new)
    pure (.r14 case direction old new)
  | ["R15", direction, sum], _ => do
    let direction ← readNat direction
    form (direction ≤ 1)
    let sum ← readName sum
    form (r.decls.any fun d => d.name == sum && d.meaning.kind == 2)
    pure (.r15 direction sum)
  | "R16" :: i :: j :: cert, _ => do
    let cert ← readNumbers cert
    pure (.r16 (← readInt i) (← readInt j) cert)
  | _, _ => .error .malformed

def Rule.certificate : Rule → List Nat
  | .r1 cert | .r9base _ cert | .r9equal _ _ _ _ cert | .r9step _ _ _ cert | .r16 _ _ cert => cert
  | _ => []

def Rule.isPair : Rule → Bool
  | .r3pair .. => true
  | _ => false

abbrev Cursor := Nat × List String

def after (word : String) : Cursor → Except (Fault × Nat) (String × Cursor)
  | (n, []) => .error (.malformed, n)
  | (n, line :: rest) =>
    if line.startsWith (word ++ " ") then .ok ((line.drop (word.length + 1)).toString, n + 1, rest)
    else .error (.malformed, n)

def atLine (n : Nat) {α : Type} (x : Read α) : Except (Fault × Nat) α := x.mapError fun f => (f, n)

def readHyps : Nat → List String → Nat → Except (Fault × Nat) (List (Tag × Lin) × Cursor)
  | n, [], _ => .ok ([], n, [])
  | n, line :: rest, count =>
    if line.startsWith "hyp " then do
      atLine n (below (count < 64))
      let words := splitWords (line.drop 4).toString
      let tag ← atLine n (readTag (words.headD ""))
      let value ← atLine n (readLin words.tail)
      let (hyps, cursor) ← readHyps (n + 1) rest (count + 1)
      pure ((tag, value) :: hyps, cursor)
    else .ok ([], n, line :: rest)

def readObligation (r : Reader) (n : Nat) (words : List String) (rest : List String) :
    Except (Fault × Nat) (Reader × Cursor) := do
  atLine n r.sourcesComplete
  atLine n (below (r.obligations.size < 4096))
  atLine n (form (words.length == 1))
  let index ← atLine n (readNat (words.headD ""))
  atLine n (form (index == r.obligations.size + 1))
  let (place, cursor) ← after "at" (n + 1, rest)
  let (what, cursor) ← after "what" cursor
  let (note, cursor) ← after "note" cursor
  let (help, cursor) ← after "help" cursor
  let (hyps, cursor) ← readHyps cursor.1 cursor.2 0
  let (goal, next) ← after "goal" cursor
  let goal ← atLine cursor.1 (readLin (splitWords goal))
  let paired := (next.2.headD "").startsWith "pair "
  let (pair, cursor) ←
    if paired then do
      let (text, following) ← after "pair" next
      let value ← atLine next.1 (readLin (splitWords text))
      pure (some value, following)
    else pure (none, next)
  let (rule, next) ← after "rule" cursor
  let line := cursor.1
  let rule ← atLine line (readRule r pair (splitWords rule))
  atLine line (form (!paired || rule.isPair))
  let certificate := r.certificate + rule.certificate.length
  atLine line (below (certificate ≤ 270336))
  pure ({ r with
    obligations := r.obligations.push ⟨line, [place, what, note, help], hyps, goal, rule⟩
    certificate := certificate }, next)

def readLines : Nat → Reader → Cursor → Except (Fault × Nat) Reader
  | 0, _, (n, _) => .error (.malformed, n)
  | _, r, (n, []) => do
    atLine (n - 1) r.sourcesComplete
    atLine (n - 1) (form (declaredTogether r.file))
    pure r
  | fuel + 1, r, (n, line :: rest) => do
    let words := splitWords line
    let kind := words.headD ""
    if kind = "obligation" then
      let (r, cursor) ← readObligation r n words.tail rest
      readLines fuel r cursor
    else
      let r ← atLine n (readDecl r kind words.tail)
      readLines fuel r (n + 1, rest)

def decode (data : ByteArray) : String := String.ofList (data.toList.map fun b => Char.ofNat b.toNat)

def encode (text : String) : ByteArray :=
  text.foldl (fun out c => out.push (UInt8.ofNat c.toNat)) ByteArray.empty

def readFile (data : ByteArray) : Except (Fault × Nat) Reader :=
  if data.size > 4194304 then .error (.limit, 0)
  else if data.size = 0 then .ok {}
  else
    let lines := (decode data).splitOn "\n"
    if lines.getLastD "" = "" then readLines (lines.length + 1) {} (1, lines.dropLast)
    else .error (.malformed, lines.length)

inductive Outcome where
  | accepted (file : File)
  | refused (file : File) (done : Done)
  | stopped (fault : Fault) (line : Nat)

def judged (F : File) : Outcome :=
  if declaredTogether F then
    match run F with
    | .error line => .stopped .limit line
    | .ok done => if done.all.all (·.2) then .accepted F else .refused F done
  else .stopped .malformed 0

def check (data : ByteArray) : Outcome :=
  match readFile data with
  | .error (fault, line) => .stopped fault line
  | .ok r => judged r.file

def Lin.show (f : Lin) : String :=
  let terms := f.terms.map fun t => toString t.2 ++ "*" ++ t.1
  " ".intercalate (if f.const ≠ 0 ∨ f.terms = [] then terms ++ [toString f.const] else terms)

def Tag.show : Tag → String
  | .req => "req"
  | .inv => "inv"
  | .guard => "guard"
  | .ssa => "ssa"
  | .cell => "cell"
  | .ens => "ens"

def Rule.words : Rule → List String
  | .r1 _ => ["R1"]
  | .r2 i j k b => ["R2", toString i, toString j, toString k, toString b]
  | .r12 i j k b => ["R12", toString i, toString j, toString k, toString b]
  | .r3 x b s => ["R3", x, toString b, toString s]
  | .r3pair x _ b s pb ps => ["R3", x, toString b, toString s, toString pb, toString ps]
  | .r4 x bound b => ["R4", x, bound.show, toString b]
  | .r5 split a b => ["R5", split.show, toString a, toString b]
  | .r9base a _ => ["R9", a]
  | .r9equal a b i j _ => ["R9", a, b, toString i, toString j]
  | .r9step a b c _ => ["R9", a, b, c]
  | .r11 x b value => ["R11", x, toString b, value.show]
  | .r13 k root => ["R13", toString k, root.show]
  | .r14 case direction old new => ["R14", toString case, toString direction, old, new]
  | .r15 direction sum => ["R15", toString direction, sum]
  | .r16 i j _ => ["R16", toString i, toString j]

def Meaning.show (name : Name) : Meaning → String
  | .app f argument => s!"app {name} {f} {argument.show}"
  | .mono a b => s!"mono {name} {a} {b}"
  | .rapp region version count => s!"rapp {name} {region} {version} {count}"
  | .cell region version index => s!"cell {name} {region} {version} {index.show}"

def Spec.show (s : Spec) : String := s!"{s.name} {s.c1} {s.c2} {s.c0} {s.v0} {s.v1}"

def Store.show (s : Store) : String :=
  let index := match s.index.terms with
    | [] => toString s.index.const
    | t :: _ => t.1
  s!"store {s.region} {s.before} {s.before + 1} {index} {s.value.show}"

def Obligation.show (o : Obligation) (number : Nat) : List String :=
  [s!"obligation {number}"] ++
  (["at", "what", "note", "help"].zip o.text).map (fun t => t.1 ++ " " ++ t.2) ++
  o.hyps.map (fun h => s!"hyp {h.1.show} {h.2.show}") ++
  [s!"goal {o.goal.show}"] ++
  (match o.rule with
    | .r3pair _ partner .. => [s!"pair {partner.show}"]
    | _ => []) ++
  [" ".intercalate ("rule" :: o.rule.words ++ o.rule.certificate.map toString)]

def printed (F : File) : String :=
  let kind := fun k => (F.decls.filter fun d => d.meaning.kind == k).map fun d => d.meaning.show d.name
  let lines := F.specs.map (fun s => "spec " ++ s.show) ++ F.specs.map (fun s => "src " ++ s.show) ++
    kind 0 ++ kind 1 ++ kind 2 ++ kind 3 ++ F.stores.map Store.show ++
    (F.obligations.zipIdx 1).flatMap fun p => p.1.show p.2
  String.join (lines.map (· ++ "\n"))

def assumed (F : File) : String :=
  let texts := F.obligations.flatMap fun o =>
    (o.hyps.filter fun h => h.1 = .req ∨ h.1 = .inv ∨ h.1 = .ens).map fun h =>
      "assume " ++ h.1.show ++ " " ++ h.2.show ++ "\n"
  let step := fun (state : Std.HashMap String Unit × Array String) text =>
    if state.1.contains text then state else (state.1.insert text (), state.2.push text)
  String.join (texts.foldl step (∅, #[])).2.toList

def explained (done : Done) : String :=
  String.join (done.all.toList.map fun d =>
    match d with
    | (_, true) => ""
    | (o, false) =>
      match o.text with
      | [place, what, note, help] => s!"error: {what}\n  --> {place}\n   | {note}\n   = help: {help}\n"
      | _ => "")

end RulSem.CrossChecker
