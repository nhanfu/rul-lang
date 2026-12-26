# The second checker of the `.oblig` certificates: report of P1 to P4

Plan: `selfhost/design/crosskernel-and-cost.md`, section A.4. Rules: `selfhost/design/oblig-format.md`. Run on 2026-12-26 on branch `rux-primitives`, start commit 1231455e.

The author of `check.py` did not open `selfhost/proof/oblig.rux`, `selfhost/rux.rux` or `selfhost/vfy.rux`. The kernel and the generator were only run. Two things limit this statement:

- `selfhost/proof/README.md` was read too. It describes the kernel. No rule was taken from it.
- The old random tests outside the repository include a script that changes the text of `selfhost/rux.rux`; the short pieces of the generator in that script were seen. They are not about a
  rule of the kernel, and the script was not taken over.

The specification was itself completed by someone who read the kernel. So agreement does not show that a rule is right. The mutants of P3 whose fault is shown by values do not depend on it.

## Files

| File | Content |
|---|---|
| `check.py` | the checker: reads one file from stdin; exit 0 accepted, 11 refused, 12 malformed, 13 over a limit. `--print` prints the canonical form. It imports only `re`, `sys`, `math` |
| `test_verdicts.py`, `recorded.txt` | P1: the recorded verdict of each tracked `.oblig` file, and the examples of the specification |
| `compare.py`, `agreement.txt` | P2: the kernel and the checker on every file; the list of verdicts |
| `mutate.py`, `seeds.py`, `structure.py`, `witness.py`, `weaken.py` | P3 |
| `random_programs.py`, `programs/` | P3: random programs, run with all checks on, and their certificates |
| `bridge.py`, `bridge_check.py`, `bridged.txt` | P4: the checks of section A.5 |
| `trials.py` | P4: the gate with broken tools |

Run `sh selfhost/check_crosskernel.sh`, and `sh selfhost/check_crosskernel.sh --trials` for the broken tools. `compare.py --update` and `bridge_check.py --update` write the stored lists again.

## Results

- P1. Red: 235 of 235 cases fail without the checker. Then: 235 the same, 30 printed forms the same byte for byte.
- P2. Red: 373 files unsupported. Then: 4343 files with 1466 different contents, no difference in the verdict, the `assume` lines, the list of refused obligations or the printed form.
- P3. Red: 105 of 176 removed conditions not caught. Then: 2400 mutants that are wrong by values (150 for each of 16 rule forms), 176 wrong by structure and the 123 stored ones, all
  refused by both. 6000 mutants of unknown truth: no difference. 174 removed conditions: with 140 a wrong certificate is accepted, with 34 the verdict or the list of refused obligations
  changes, 0 not caught. Two conditions were taken out of `check.py` because others imply them.
- P4. The gate is green (54 seconds with 12 processors). With each of five broken tools it is red (`--trials`, about 5 minutes; the numbers are lines of FAIL):
  a checker with a wrong sign 9960; a checker without rule R12 807; a checker that accepts everything 10832; a kernel that accepts everything 12832; a generator that leaves out
  one store line of a program that both checkers still accept 5, all from the bridge.

## Findings about the kernel

None. No file, mutant or random program gave a difference in which one side accepts. The two known differences are lines with two faults (Q28 of the specification); both sides do not accept them.

## Gaps in the specification

Q28 to Q31 in section 11.6 of `oblig-format.md`.

## What the bridge can and cannot do

`bridge.py` reads 845 of 1944 tracked programs; 225 of them have a certificate that both checkers accept. For any other program it says "not bridged". Of the ones it reads, it lists the
calls, returns, invariants, accesses, spec functions and stores. Left out lines are caught in each of these categories (`bridge_check.py` prints the counts).

What it does not catch, seen in the trials:

- 14 left out obligations at a place that has helper obligations with the same position and text (rules R5 and R12). The bridge counts, it does not read the form.
- Invariants that the generator adds itself are not in the source, so there is nothing to compare.
- An access with `@bound(N)` has no obligation in the certificate. The file is accepted with `proved 0`, also when the index is out of range; the verifier refuses the program (tests
  `refuse_g13_*`). The plan says that each access has its two obligations; for these it is not so. The bridge says "not bridged".
- A program with a parameter type other than a plain number, with a struct, lease, channel, `switch` or module is not read.
- The entries under "still trusted" in A.5. For each one `bridge_check.py` has a false certificate that both checkers accept and the bridge does not notice.

The `store` row lists only 17 store lines, all in functions without a branch, a loop or a call. This is few. The gate prints what stays trusted.

## Not done

- The plan asks for a trial with a kernel that has one condition removed, and that each condition removed from either checker is noticed. That needs the source of the kernel, which this
  work may not open. In its place the trial uses a kernel that accepts everything. The conditions were removed one at a time only from `check.py`.
- The acceptance test of P0 (a second reader by hand) was not run. P1 began without it, on the instruction of the user.
- P5 and Part B.
