# The Lean checker of the `.oblig` certificates (P5)

Plan: `crosskernel-and-cost.md`, section A.4 P5. Rules: `oblig-format.md` and, for the laws and the cost lines, `cost-format.md`. Written 2026-12-26; the laws and the cost lines were
added the same day, after C4 to C7 of Part B.

## What exists

| Where | File | Content |
|---|---|---|
| Lean project | `RulSem/CrossCheckerRules.lean` | linear forms, declarations, the check of each rule, the run over a file |
| Lean project | `RulSem/CrossCheckerCost.lean` | the normal form of `cost-format.md` 5.2 and the check of the cost blocks |
| Lean project | `RulSem/CrossCheckerText.lean` | the reader, the limits, the verdict, the printed form |
| Lean project | `RulSem/CrossCheckerMain.lean` | the program `crosschecker` (one new entry in `lakefile.toml`) |
| Lean project | `RulSem/CrossCheckerSem.lean` | what a certificate means |
| Lean project | `RulSem/CrossCheckerRun.lean` | what a run of a function is and how many steps it takes (`Takes`), and what a cost block claims (`Costs`) |
| Lean project | `RulSem/CrossCheckerTheorems.lean` | the 28 statements. The proofs are in `CrossCheckerLin`, `World`, `Parts`, `Induct`, `Read`, `Law`, `Poly`, `Placed`, `CostSound`, `CostExample`, `Sound` |
| here | `tools/crosskernel/check_lean.sh` | the gate. `--trials` runs it on two copies of the Lean project that are wrong on purpose |
| here | `lean_agreement.py`, `lean_agreement.txt` | the comparison with `check.py`, and the smallest counts that are allowed |
| here | `cost_mutants.py` | more inputs for the comparison: the examples of `cost-format.md`, blocks at the limits, certificates of random programs with a `cost` clause, and 6000 changed certificates |
| here | `lean_theorems.py`, `lean_theorems.txt` | the build of the theorems, the search for open proofs, and the axioms of each theorem |

The Lean project is `tools/lean/` in this repository, or `LEAN_PROOF`.

## What is proved

A world gives an integer to every name, a function to every spec function, a content to every state of a region and a function `log` for the `ilog2` lines. `log n` is `ilog2 n` of
`RulSem/Math.lean` for n >= 1 and any integer for n < 1. It fits a file when every declaration has the meaning of
section 3 of the format. All numbers are integers of any size.

| Theorem | Statement in words |
|---|---|
| `r1_sound`, `r2_sound`, `r12_sound`, `r3_sound`, `r3_pair_sound`, `r4_sound`, `r5_sound`, `r9_base_sound`, `r9_equal_sound`, `r9_step_sound`, `r11_sound`, `r13_sound`, `r14_sound`, `r15_sound`, `r16_sound` | when the check of the rule says yes, the hyps give the goal in every world that fits. For R3 and R4: for every value of the variable in its range. Rules that name earlier obligations assume that those were accepted rightly; `file_sound` removes this assumption |
| `cells_sound` | when the check of section 6 says yes, the hyps with the tag `cell` follow from the other hyps |
| `r17_min_sound`, `r17_nonneg_sound`, `r17_power_sound` | the same as for the other rules, for the five laws of R17 (`min_eq_left` and `min_eq_right`; `ilog2_nonneg`; `pow2_ilog2_le` and `lt_pow2_ilog2`) |
| `laws_sound` | when the check of `cost-format.md` section 3 says yes, the hyps with the tag `law` follow from the hyps that have neither the tag `law` nor `cell` |
| `normal_sound` | two linear forms with the same normal form have the same value in every world that fits |
| `cost_sound` | in an accepted file, for every cost block: a run that starts in a world where the `req` hyps of the closed obligations hold takes at most the clause. See the next section |
| `text_cost_sound` | the same, starting from the bytes of the file |
| `cost_reached` | for the block of the sum of B.5.1 and every n >= 0 there is a run with exactly 3 * n + 4 steps. So `cost_sound` is not about nothing, and this clause cannot be 1 smaller |
| `cost_min_sound` | in an accepted file, for every lower block: a complete run that starts in a world where the `req` hyps of the closed obligations hold takes at least the clause. Complete runs are `Completes` in `CrossCheckerRun.lean`: every part is run to its end, a loop is left in a state where the hyps of O2 hold and V is the number of its iterations, and a part may take more steps than it counts |
| `text_cost_min_sound` | the same, starting from the bytes of the file |
| `cost_min_reached` | for the block of the sum with the clause 3 * n + 4 and every n >= 0 there is a complete run with exactly that many steps |
| `world_exists` | for every choice of the undeclared names and of the states that no store makes, a world that fits exists. So the other theorems are not about nothing. This uses the test for circles |
| `file_sound` | in an accepted file every obligation holds, from the hyps that are tagged neither `cell` nor `law` alone |
| `text_sound` | the same, starting from the bytes of the file |
| `power_is_pow2` | the spec function with the line `2 0 0 1 2` is `pow2` of `RulSem/Math.lean` for arguments from 0 |

Every theorem uses the axioms `propext`, `Classical.choice` and `Quot.sound` and no other. There is no `sorry`.

`file_sound` is stronger than section 7 of the format, which takes the `cell` hyps as given too.

## What a run is

`Takes F B n place w t` says: with n frames left, a run of this part of block B that started in the world w can take t steps. It follows the table of B.3.2:

| Part | A run takes |
|---|---|
| `zero`, `one` | 0; 1 |
| `seq` | the steps of A plus the steps of B |
| `alt` | the steps of A, or the steps of B |
| `loop A K` | 1, plus for each of at most K iterations the steps of A and 1 |
| `iter A V O1 O2` | the same for any number of iterations, when for the iteration with the number m = 0, 1, ... there is a state with V = m in which the hyps of O2 hold |
| `call G O1 O2` | the steps of a run of G, when there is a state in which the hyps of O1 hold and G starts with the values of the arguments in that state and with its own `req` hyps true |
| `self` | the steps of another run of F with one frame less, from any start where the `req` hyps hold |
| every part | also 0: a run may stop early, by `break`, `return` or a trap |

A state of a loop or a call is a world of its own. It has the values of w for the parameters of F and may give any value to every other name.

## The checks of the cost lines and their theorems

| Check | Theorem |
|---|---|
| U of every part, S, the goals of O, O1 and O2, closed forms, the tags of closed obligations, the arguments in the clause of G, the order of the blocks, DEPTH | used in the proof of `cost_sound` |
| the counter of an `iter` is new, a parameter is not declared and not twice in the list | none, see gap 2 |
| every part is used, and once | none, see gap 3 |
| a hyp of a closed obligation is about the parameters only | none, see gap 4 |
| the bounds of 5.2 and the limits of 5.4 | none is needed: they can only refuse |

## Gaps

1. That the parts describe the program is not proved, and neither is that the hyps of O2 and O1 hold in the states of the program. The format says so too. `bridge.py` compares the parts
   with the source. The table of B.3.2 was turned into `Takes` by hand.
2. In `Takes` each loop has its own states. Two loops with one counter, or a counter that is a parameter, would make the hyps of O2 speak about another number than the generator means. The
   reader refuses this, but the harm is in the step from the program to the lines, so it is outside `cost_sound`.
3. `cost_sound` is true without the condition that every part is used once. A part that is not used means that the generator lost a statement: again the step from the program to the lines.
4. `cost_sound` starts from "the `req` hyps of the closed obligations hold at the start". That these hyps are the `requires` of the function, and speak about its parameters only, is checked
   but is not a part of the statement.
5. That two forms with the same value get the same normal form is not proved, only compared. A mistake there refuses a right certificate and accepts no wrong one.
6. `cost_reached` is about the block written as a Lean value. That the reader makes this value from the text of the example is not proved.

## Agreement

`lean_agreement.py` gives both checkers the files of P2, the examples of both format documents, all mutants and seeds of P3, the certificates of the random programs, and the inputs of
`cost_mutants.py`: 23485 inputs with 18952 different contents. It compares the verdict, the `assume` and `bound` lines, the list of refused obligations with their texts, the part at which
a cost is not shown, and the printed form. The line number and the reason of a malformed file are not compared.

Before the laws and the cost lines were known to the Lean checker there were 489 differences and two counts below the stored ones. The gate prints
the first 40; all of these are "lean malformed". After it no input
differs, so neither side was found to be against the specification and neither was corrected.

The two counts, malformed (731 to 713) and limit (72 to 70), were not a fault of a checker. 6000 mutants are drawn from the list of all `.oblig` files, and C2 added ten files to
`packages/math/laws`, so other mutants are drawn. With the ten files left out the mutants give 62 more malformed and 6 more over a limit. The stored counts are now those of the larger set.

## Limits

- The theorems are about the Lean checker, not about `check.py` and not about the Rux kernel. `check.py` is trusted only through this agreement and the mutants.
- The theorems are about the Lean definitions. The compiled program also trusts the Lean compiler, its runtime, the C compiler and `CrossCheckerMain.lean`.
- That the reader understands the text as section 2 of the format says is not proved. `text_sound` speaks about the file that the reader returns. The printed form is only compared.
- Only "accepted means true" is proved. That a right certificate is accepted, that "refused", "malformed" and "over a limit" are told apart rightly, and that the test for circles finds no
  circle where none is, is only compared.
- The meaning of the declarations in `CrossCheckerSem.lean` was written by hand from section 3 of the format.
- What section 7 of the format takes on trust stays trusted: that the generator describes the program.
- The two checkers are not fully independent. The author of the Lean checker read `check.py`, as the plan of this phase says. A mistake that both share in the reader would not be seen. A
  shared mistake in a rule that makes it unsound would stop the proof.
- `oblig.rux`, `rux.rux`, `vfy.rux` and `proof/cost.rux` were not opened. The Lean project has older files that copy rules of the kernel by hand (`RulSem/Kernel`, `RulSem/Sound.lean`). The first 80 lines of
  `Sound.lean`, about R13, were seen; `RulSem/Kernel` was not opened. Nothing was taken from them.

## Red trials

Before the checker existed, the agreement failed, and the file of statements did not build. `check_lean.sh --trials`:

| Change in a copy of the Lean project | Red parts |
|---|---|
| R14 without its case fact | agreement (Lean accepts, Python refuses) and theorems (the proof does not build) |
| a loop without the step of each test | agreement (Lean refuses, Python accepts) and theorems |
| O1 of a loop may use a `guard` hyp | agreement and theorems |
| a lower block without the obligation that the iterations are at least 0 | agreement and theorems |
| a `law` hyp may rest on one that is not shown yet | agreement and theorems |
| the proof of `r1_sound` left open | theorems |
