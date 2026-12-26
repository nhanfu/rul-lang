import RulSem.CrossCheckerText
import RulSem.Math
import Mathlib.Algebra.Order.Ring.Int

namespace RulSem.CrossChecker

def eval (ρ : Name → Int) (f : Lin) : Int := (f.terms.map fun t => t.2 * ρ t.1).sum + f.const

structure World where
  val : Name → Int
  fn : Name → Int → Int
  mem : Name → Nat → Int → Int
  log : Int → Int

def Meaning.value (w : World) : Meaning → Int
  | .app f argument => w.fn f (eval w.val argument)
  | .mono a b => w.val a * w.val b
  | .cell region version index => w.mem region version (eval w.val index)
  | .rapp region version count => ((List.range count).map fun (j : Nat) => w.mem region version j).sum
  | .ilog2 argument => w.log (eval w.val argument)
  | .min a b => RulSem.Math.min (eval w.val a) (eval w.val b)

structure Spec.Holds (s : Spec) (f : Int → Int) : Prop where
  zero : f 0 = s.v0
  one : f 1 = s.v1
  step : ∀ n, 2 ≤ n → f n = s.c1 * f (n - 1) + s.c2 * f (n - 2) + s.c0

structure Fits (F : File) (w : World) : Prop where
  decls : ∀ d ∈ F.decls, w.val d.name = d.meaning.value w
  stores : ∀ s ∈ F.stores, ∀ i, w.mem s.region (s.before + 1) i =
    if i = eval w.val s.index then eval w.val s.value else w.mem s.region s.before i
  specs : ∀ s ∈ F.specs, s.Holds (w.fn s.name)
  logs : ∀ n, 1 ≤ n → w.log n = RulSem.Math.ilog2 n

def Undeclared (F : File) (x : Name) : Prop := ∀ d ∈ F.decls, d.name ≠ x

def Unmade (F : File) (region : Name) (version : Nat) : Prop :=
  ∀ s ∈ F.stores, ¬ (s.region = region ∧ s.before + 1 = version)

def Valid (F : File) (o : Obligation) : Prop :=
  ∀ w, Fits F w →
    (∀ f ∈ o.given, 0 ≤ eval w.val f) →
    (∀ x bound, o.rule.scope = some (x, bound) →
      0 ≤ w.val x ∧ ∀ hi, bound = some hi → w.val x < eval w.val hi) →
    0 ≤ eval w.val o.goal

def Meaningful (F : File) : Prop :=
  ∀ (val : Name → Int) (mem : Name → Nat → Int → Int) (log : Int → Int), ∃ w, Fits F w ∧
    (∀ x, Undeclared F x → w.val x = val x) ∧
    (∀ region version, Unmade F region version → w.mem region version = mem region version) ∧
    ∀ n, n < 1 → w.log n = log n

structure Alters (F : File) (w w' : World) (x : Name) (t : Int) : Prop where
  fits : Fits F w'
  new : w'.val x = t
  names : ∀ y, Undeclared F y → y ≠ x → w'.val y = w.val y
  states : ∀ region version, Unmade F region version → w'.mem region version = w.mem region version
  fn : w'.fn = w.fn
  log : w'.log = w.log

def GoalHolds (F : File) (o : Obligation) (w : World) : Prop :=
  match o.rule.scope with
  | none => 0 ≤ eval w.val o.goal
  | some (x, bound) => ∀ t w', 0 ≤ t → (∀ hi, bound = some hi → t < eval w.val hi) →
      Alters F w w' x t → 0 ≤ eval w'.val o.goal

def Follows (F : File) (o : Obligation) : Prop :=
  ∀ w, Fits F w → (∀ f ∈ o.facts, 0 ≤ eval w.val f) → GoalHolds F o w

def Claim (F : File) (o : Obligation) : Prop :=
  ∀ w, Fits F w → (∀ f ∈ o.given, 0 ≤ eval w.val f) → GoalHolds F o w

def ReadJudged (F : File) (o : Obligation) : Prop :=
  match o.rule with
  | .r14 case direction old new => judgeR14 F o case direction old new = true
  | .r15 direction sum => judgeR15 F o direction sum = true
  | _ => False

structure DoneSound (F : File) (done : Done) : Prop where
  claims : ∀ i o, done.accepted? i = some o → Claim F o
  reads : ∀ o ∈ done.reads, ReadJudged F o

end RulSem.CrossChecker
