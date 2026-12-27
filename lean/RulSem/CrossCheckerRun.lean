import RulSem.CrossCheckerSem

namespace RulSem.CrossChecker

def Given (F : File) (i : Nat) (w : World) : Prop :=
  ∀ o, F.obligations[i - 1]? = some o → ∀ f ∈ o.given, 0 ≤ eval w.val f

def Required (F : File) (i : Nat) (w : World) : Prop :=
  ∀ o, F.obligations[i - 1]? = some o → ∀ h ∈ o.hyps, h.1 = .req → 0 ≤ eval w.val h.2

def Shape.shownAtEntry : Shape → List Nat
  | .alt _ _ i j _ => [i, j]
  | .iter _ _ i _ _ => [i]
  | .call _ _ j _ _ => [j]
  | _ => []

def Block.shownAtEntry (B : Block) : List Nat := B.shown :: B.parts.flatMap Shape.shownAtEntry

structure Entry (F : File) (B : Block) (w : World) : Prop where
  fits : Fits F w
  required : ∀ i ∈ B.shownAtEntry, Required F i w

structure During (F : File) (B : Block) (w u : World) : Prop where
  fits : Fits F u
  parameters : ∀ x ∈ B.parameters, u.val x = w.val x
  fn : u.fn = w.fn
  log : u.log = w.log

structure Enters (F : File) (G : Block) (arguments : List Lin) (u e : World) : Prop where
  entry : Entry F G e
  parameters : G.parameters.map e.val = arguments.map (eval u.val)
  fn : e.fn = u.fn
  log : e.log = u.log

def File.block? (F : File) (name : Name) : Option Block := F.blocks.find? fun B => B.name = name

def File.lower? (F : File) (name : Name) : Option Block := F.lowers.find? fun B => B.name = name

def Block.shape? (B : Block) (p : Nat) : Option Shape := B.parts[p - 1]?

inductive Place where
  | part (p : Nat)
  | many (p times : Nat)

inductive Takes (F : File) : Block → Nat → Place → World → Nat → Prop
  | stop (B : Block) (n p : Nat) (w : World) : Takes F B n (.part p) w 0
  | one {B : Block} {n p : Nat} {w : World} (h : B.shape? p = some .one) : Takes F B n (.part p) w 1
  | seq {B : Block} {n p a b s t : Nat} {w : World} (h : B.shape? p = some (.seq a b))
      (first : Takes F B n (.part a) w s) (second : Takes F B n (.part b) w t) : Takes F B n (.part p) w (s + t)
  | left {B : Block} {n p a b i j t : Nat} {bound : Lin} {w : World} (h : B.shape? p = some (.alt a b i j bound))
      (run : Takes F B n (.part a) w t) : Takes F B n (.part p) w t
  | right {B : Block} {n p a b i j t : Nat} {bound : Lin} {w : World} (h : B.shape? p = some (.alt a b i j bound))
      (run : Takes F B n (.part b) w t) : Takes F B n (.part p) w t
  | loop {B : Block} {n p a count k t : Nat} {w : World} (h : B.shape? p = some (.loop a count)) (small : k ≤ count)
      (runs : Takes F B n (.many a k) w t) : Takes F B n (.part p) w (1 + t)
  | iter {B : Block} {n p a i j k t : Nat} {counter : Name} {bound : Lin} {w : World}
      (h : B.shape? p = some (.iter a counter i j bound))
      (states : ∀ m : Nat, m < k → ∃ u, During F B w u ∧ u.val counter = m ∧ Given F j u)
      (runs : Takes F B n (.many a k) w t) : Takes F B n (.part p) w (1 + t)
  | call {B G : Block} {n p i j t : Nat} {g : Name} {arguments : List Lin} {bound : Lin} {w u e : World}
      (h : B.shape? p = some (.call g i j arguments bound)) (near : During F B w u) (facts : Given F i u)
      (found : F.block? g = some G) (enters : Enters F G arguments u e)
      (run : Takes F G G.depth (.part G.body) e t) : Takes F B n (.part p) w t
  | self {B : Block} {n p t : Nat} {w e : World} (h : B.shape? p = some .self) (frame : 1 ≤ n) (entry : Entry F B e)
      (run : Takes F B n (.part B.body) e t) : Takes F B (n + 1) (.part p) w t
  | none (B : Block) (n p : Nat) (w : World) : Takes F B n (.many p 0) w 0
  | more {B : Block} {n p k s t : Nat} {w : World} (runs : Takes F B n (.many p k) w s)
      (run : Takes F B n (.part p) w t) : Takes F B n (.many p (k + 1)) w (s + t + 1)

def Costs (F : File) (B : Block) : Prop :=
  ∀ w, Entry F B w → ∀ t, Takes F B B.depth (.part B.body) w t → (t : Int) ≤ eval w.val B.clause

inductive Completes (F : File) : Block → Place → World → Nat → Prop
  | zero {B : Block} {p : Nat} {w : World} (h : B.shape? p = some .zero) : Completes F B (.part p) w 0
  | one {B : Block} {p : Nat} {w : World} (h : B.shape? p = some .one) : Completes F B (.part p) w 1
  | seq {B : Block} {p a b s t : Nat} {w : World} (h : B.shape? p = some (.seq a b))
      (first : Completes F B (.part a) w s) (second : Completes F B (.part b) w t) : Completes F B (.part p) w (s + t)
  | left {B : Block} {p a b i j t : Nat} {bound : Lin} {w : World} (h : B.shape? p = some (.alt a b i j bound))
      (run : Completes F B (.part a) w t) : Completes F B (.part p) w t
  | right {B : Block} {p a b i j t : Nat} {bound : Lin} {w : World} (h : B.shape? p = some (.alt a b i j bound))
      (run : Completes F B (.part b) w t) : Completes F B (.part p) w t
  | iter {B : Block} {p a i j k t : Nat} {counter : Name} {bound : Lin} {w u : World}
      (h : B.shape? p = some (.iter a counter i j bound))
      (near : During F B w u) (left : u.val counter = k) (facts : Given F j u)
      (runs : Completes F B (.many a k) w t) : Completes F B (.part p) w (1 + t)
  | call {B G : Block} {p i j t : Nat} {g : Name} {arguments : List Lin} {bound : Lin} {w u e : World}
      (h : B.shape? p = some (.call g i j arguments bound)) (near : During F B w u) (facts : Given F i u)
      (found : F.lower? g = some G) (enters : Enters F G arguments u e)
      (run : Completes F G (.part G.body) e t) : Completes F B (.part p) w t
  | uncounted {B : Block} {p t : Nat} {w : World} (extra : Nat) (run : Completes F B (.part p) w t) :
      Completes F B (.part p) w (t + extra)
  | none (B : Block) (p : Nat) (w : World) : Completes F B (.many p 0) w 0
  | more {B : Block} {p k s t : Nat} {w : World} (runs : Completes F B (.many p k) w s)
      (run : Completes F B (.part p) w t) : Completes F B (.many p (k + 1)) w (s + t + 1)

def CostsAtLeast (F : File) (B : Block) : Prop :=
  ∀ w, Entry F B w → ∀ t, Completes F B (.part B.body) w t → eval w.val B.clause ≤ (t : Int)

end RulSem.CrossChecker
