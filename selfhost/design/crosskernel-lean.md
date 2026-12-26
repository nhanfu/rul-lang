# The Lean checker of the `.oblig` certificates (P5)

Plan: `crosskernel-and-cost.md`, section A.4 P5. Rules: `oblig-format.md`. Written 2026-12-26.

## What exists

| Where | File | Content |
|---|---|---|
| Lean project | `RulSem/CrossCheckerRules.lean` | linear forms, declarations, the check of each rule, the run over a file |
| Lean project | `RulSem/CrossCheckerText.lean` | the reader, the limits, the verdict, the printed form |
| Lean project | `RulSem/CrossCheckerMain.lean` | the program `crosschecker` (one new entry in `lakefile.toml`) |
| Lean project | `RulSem/CrossCheckerSem.lean` | what a certificate means |
| Lean project | `RulSem/CrossCheckerTheorems.lean` | the 20 statements. The proofs are in `CrossCheckerLin`, `World`, `Parts`, `Induct`, `Read`, `Sound` |
| here | `selfhost/crosskernel/check_lean.sh` | the gate. `--trials` runs it on two copies of the Lean project that are wrong on purpose |
| here | `lean_agreement.py`, `lean_agreement.txt` | the comparison with `check.py`, and the smallest counts that are allowed |
| here | `lean_theorems.py`, `lean_theorems.txt` | the build of the theorems, the search for open proofs, and the axioms of each theorem |

The Lean project is `~/projects/lean-proof`, or `LEAN_PROOF`.

## What is proved

A world gives an integer to every name, a function to every spec function and a content to every state of a region. It fits a file when every declaration has the meaning of
section 3 of the format. All numbers are integers of any size.

| Theorem | Statement in words |
|---|---|
| `r1_sound`, `r2_sound`, `r12_sound`, `r3_sound`, `r3_pair_sound`, `r4_sound`, `r5_sound`, `r9_base_sound`, `r9_equal_sound`, `r9_step_sound`, `r11_sound`, `r13_sound`, `r14_sound`, `r15_sound`, `r16_sound` | when the check of the rule says yes, the hyps give the goal in every world that fits. For R3 and R4: for every value of the variable in its range. Rules that name earlier obligations assume that those were accepted rightly; `file_sound` removes this assumption |
| `cells_sound` | when the check of section 6 says yes, the hyps with the tag `cell` follow from the other hyps |
| `world_exists` | for every choice of the undeclared names and of the states that no store makes, a world that fits exists. So the other theorems are not about nothing. This uses the test for circles |
| `file_sound` | in an accepted file every obligation holds, from the hyps that are not tagged `cell` alone |
| `text_sound` | the same, starting from the bytes of the file |
| `power_is_pow2` | the spec function with the line `2 0 0 1 2` is `pow2` of `RulSem/Math.lean` for arguments from 0 |

Every theorem uses the axioms `propext`, `Classical.choice` and `Quot.sound` and no other. There is no `sorry`.

`file_sound` is stronger than section 7 of the format, which takes the `cell` hyps as given too.

## Agreement

`lean_agreement.py` gives both checkers the files of P2, the examples of the format, all mutants and seeds of P3, and the certificates of the random programs: 16224 inputs with 12439
different contents. It compares the verdict, the `assume` lines, the list of refused obligations with their texts, and the printed form. The first run had no difference, so no side was
corrected. The line number and the reason of a malformed file are not compared.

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
- `oblig.rux`, `rux.rux` and `vfy.rux` were not opened. The Lean project has older files that copy rules of the kernel by hand (`RulSem/Kernel`, `RulSem/Sound.lean`). The first 80 lines of
  `Sound.lean`, about R13, were seen; `RulSem/Kernel` was not opened. Nothing was taken from them.

## Red trials

Before the checker existed, the agreement failed, and the file of statements did not build. `check_lean.sh --trials`:

| Change in a copy of the Lean project | Red parts |
|---|---|
| R14 without its case fact | agreement (Lean accepts, Python refuses) and theorems (the proof does not build) |
| the proof of `r1_sound` left open | theorems |
