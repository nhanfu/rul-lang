# Cross-checker for proof certificates, and proofs of cost

Status: phases P1 to P4 of Part A are done (`doc/design/crosskernel-report.md`, gate `rux/check_crosskernel.sh`). Part B is done: C1 to C7 as planned. C8 first stopped at a report (`d4ed35d1`); the logarithmic bounds for halving loops and binary search came later, in step S5 of `cost-coverage.md` (`678e6560`). Its gate is `rux/check_cost.sh`; the language is described in `cost-clauses.md`. The text of Part B below is the plan as it was written. Written 2026-12-26 at commit f7253841 of branch `rux-primitives`.

Part A plans a second checker for the proof certificates. Part B plans proofs that a function takes at most a stated number of steps. Part C gives the
order and the gates. Part D lists the decisions for the user. Section 0.3 says where each number comes from.

## 0. Before the parts

### 0.1 Words used here

| Word | Meaning |
|---|---|
| obligation | one claim that must hold for a program to be proved: "from these facts, this expression is >= 0" |
| certificate | the obligation together with the rule and the numbers that show it holds. It is text in a file ending in `.oblig` |
| generator | the part of the Rux compiler (`rux/rux.rux`) that writes the `.oblig` text from a program. It is not trusted to find proofs, but see "trust" |
| Rux kernel | `rux/proof/oblig.rux`, the program that checks an `.oblig` file and accepts or refuses it |
| cross-checker | the second checker planned in Part A, written in Python |
| linear form | a sum such as `2*i -1*n 5`: whole-number factors times names, plus a constant |
| hyp | a fact that an obligation may use, written as a linear form that is >= 0 |
| goal | the linear form that the obligation claims is >= 0 |
| R1 to R16 | the rules of the Rux kernel, defined in `rux/proof/README.md`. R1 is linear arithmetic: a weighted sum of the facts and the negated goal gives a contradiction |
| trust | what an accepted file does not prove. The trust table is in `rux/proof/README.md` (decision D-P98 of `rux-proof.md`) |
| gate | a script with an expected count of passes. A change is accepted only when the gates pass |
| mutant | a file or program changed on purpose so that it is wrong. A checker must refuse it |
| verifier | `rux/vfy.rux`, which checks the compiled program, not the certificates |
| ghost | exists only in contracts and proofs. It produces no code |
| spec fn | the ghost function that Rux has today: a recurrence in one argument, usable in contracts |
| law | a statement about a ghost function that the kernel accepts without proof |
| step | the unit of cost in Part B. It is defined by counting rules, not by a clock |
| D-P98, D-M17, ... | entries of the decision list in `doc/design/rux-proof.md` |

### 0.2 The two parts are linked

The Rux kernel is the program whose mistakes nobody else catches. Part B adds laws to it. A law is accepted without proof, so a wrong law is worse
than a wrong program: every proof that uses it is wrong and nothing reports it. The cross-checker gives each law a second, separate statement and a
test over small values. That is why Part B waits for Part A.

### 0.3 Where the numbers come from

- "Measured" means measured for this plan on 2026-12-26 with the binaries in `rux/build`, on a machine with 12 processors. The scripts were
  throwaway and are not in the repository.
- Gate counts are taken from `/home/nhanjs/.claude/jobs/1082fd7b/tmp/empbiz/gates/final.txt` (a run at f7253841). They were not run again for this
  plan.
- Other numbers name their file.

### 0.4 What the author of this plan has seen

P0 below asks for a specification written without looking at `oblig.rux`. While preparing this plan its author saw the names of the functions and
constants of `oblig.rux` and the text of its parser for rule R9. So P0 must be written by someone else, in a session that has not opened that file.

# Part A. The cross-checker

## A.1 Purpose

`rux/proof/oblig.rux` has 3997 lines (measured). It is written in Rux and compiled by the Rux compiler. No second implementation exists. A
mistake in it, or in the compiler that builds it, can accept a false claim. Such mistakes happened: `rux-proof.md` records D-P74 (rule R4), D-P78c (a
product that wrapped to 0) and D-P97 (declarations that depend on themselves). Each let the kernel accept a false statement until it was found.

The cross-checker is a second program, written separately, that reads the same `.oblig` text and gives its own verdict. Two programs that share no
code and no compiler are unlikely to have the same mistake by accident. They can still share a mistake of the written rules; P5 is for that.

## A.2 Limits, stated first

- It checks certificates. It does not check the generator. If the generator describes the program wrongly, both checkers accept the wrong description.
- The facts that the generator writes are covered only by the bridge checks of section A.5, and only as far as that section says.
- Agreement is evidence, not proof. Both may be wrong in the same way when the rule text is wrong.
- It trusts the Python interpreter, the operating system and its own code.
- It does not replace the Rux kernel. `rulc` keeps using the Rux kernel; the cross-checker runs in a gate.

## A.3 Language

Recommendation: Python first.

- Small. The checker reads text, adds integers and compares forms. It needs only the standard library.
- Easy to audit. A person can read one function per rule beside the rule text.
- Whole numbers have no size limit. The mistake of D-P78c, a product that wraps in 64 bits, cannot occur.
- No shared code with Rux: other language, other runtime, no Rux compiler in the chain.

| Language | For | Against |
|---|---|---|
| Python | the reasons above; present on the machine (3.14.4, measured) and already used by test scripts of the repository | slow; the interpreter is large and trusted |
| C | fast; small runtime | memory faults can change a verdict silently; needs its own big integers or the same overflow argument as the Rux kernel |
| Rust | memory safe; fast | no big integers in the standard library; a toolchain that this branch does not need today (`rustc` is not on the path here, measured) |
| Lean | the checker itself can be proved correct | a proof is needed for each rule before it is worth more than a test; reading and changing it needs Lean knowledge |

Lean is a later phase (P5), because it answers another question. P1 to P4 ask "do two implementations agree?". Lean asks "is the rule itself right,
and does the checker follow it?". The second question is only useful for a checker whose rules are fixed, and P0 to P4 fix them.

Speed is not a reason against Python here. Measured: parsing every hyp and goal of all generated files (section A.4, P2) in Python took 0.6 seconds
with 6 processes. That is parsing only; the time of the checks is not known.

## A.4 Phases

### P0. A written specification

- Entry condition: this plan is approved. The author has not read `oblig.rux`.
- Sources: `rux/proof/README.md` and `doc/design/rux-proof.md`, nothing else.
- Deliverable: `doc/design/oblig-format.md`. It gives the grammar of every line, the meaning of each declaration, each rule as a list of
  conditions, all limits, and the four verdicts below.
- Where the sources do not say something, the specification says "not documented" and asks. The answer goes into the specification as a decision, not
  as a copy of the code.
- Acceptance test: a second reader, given only the specification, decides the 27 files of `rux/tests/proof/accept` and at least one mutant for
  each rule by hand and gets the recorded verdict. Every line kind and every rule that occurs in a `.oblig` file of the repository has a section.

Gaps in the documents that are known now. P0 must close them:

1. The `rapp` line has no syntax in the README. It is described in `rux-proof.md` section 30 (`rapp NAME REG VER LIN`).
2. Rule R15 is mentioned in the README, but its syntax and conditions are only in `rux-proof.md` section 30.
3. Rule R9 has three forms: base, congruence and recurrence. The README has only the base form. The text of D-M28 describes the other two without
   their exact syntax and without the order of the numbers.
4. The README gives the limits of numbers, terms, hyps and obligations. It does not give the largest number of declarations of each kind.
5. Four verdicts are needed: accepted, refused, malformed, over a limit. The Rux kernel exits with 1 for the second and the third.

### P1. Linear arithmetic

- Entry condition: P0 accepted.
- Deliverable: `tools/crosskernel/check.py`: the reader of the format, all checks of declarations, and rule R1. A file with any other rule gets the
  verdict "unsupported", which is never counted as accepted.
- Reason to begin here: R1 is most of the work the kernel does. Measured on all generated files: 251,243 of 252,686 obligations use R1.
- Red test first: a test list with expected verdicts exists before the checker and fails.
- Acceptance test: every tracked `.oblig` file that uses only R1 gets the recorded verdict; the printed form (as `oblig --print`) of the 3 files in
  `rux/tests/proof/ir` is the same byte for byte.

### P2. Agreement with the Rux kernel

- Entry condition: P1 accepted.
- First step: add the other rules, one at a time, each with its accepting files and its mutants: R16, R13, R2 and R12, R5, R4, R3 (both forms), R11,
  R9 (three forms), R14, R15, and the check that a hyp tagged `cell` has its earlier obligation. The brief for this plan names only linear arithmetic
  for P1 and every file for P2. The second is impossible without these rules, so they are listed here.
- Deliverable: a comparison script and a stored list with one line per file: name, verdict of the Rux kernel, verdict of the cross-checker.
- Acceptance test: no difference in the verdict of the file, nor in the list of refused obligations. "Unsupported" does not occur. Any difference is a
  bug to investigate: in the kernel, in the cross-checker, or in the specification. The investigation is written down with the file that shows it. No
  difference may be put on an allowed list.

What "every file" means. Correction: the request says about 1900 programs with `.oblig` files. That is the number of Rux programs, not of `.oblig`
files. Measured:

| What | Count |
|---|---|
| tracked `.oblig` files | 167: 123 mutants, 27 accept, 4 beside programs, 3 ir, 5 merge, 5 in `packages/math` |
| tracked `.rux` files | 1944 |
| `.rux` files for which the generator writes obligations with `--oblig` | 1270: 570 accepted, 700 refused |
| the same with `--oblig-jumps` | 1420: 626 accepted, 794 refused |
| the same with `--oblig-data` | 1466: 638 accepted, 828 refused |
| generated files in the three modes together | 4156, of which 1283 have different contents |
| different contents: accepted, refused | 466, 817 |

Many refusals are intended: the programs in `rux/tests/attack` are wrong on purpose. Library certificates of a `use` header were not merged in
this measurement, so a program that needs one counts as refused here. P2 must merge them with `rux/proof/merge_use.sh`, as `rulc` does, and count
again.

So P2 compares the 167 tracked files and all generated files. Making and checking the generated files with the Rux tools took 17 seconds with 8
processes (measured).

Rules that the generator never writes have no generated file. In this measurement those are R2 and R3. They are covered only by the tracked files, so
their mutants in P3 matter more.

### P3. Wrong certificates

- Entry condition: P2 has no open difference.
- Deliverable: `tools/crosskernel/mutate.py`, with a fixed random seed, and the random program tests that exist today only in
  `/home/nhanjs/.claude/jobs/1082fd7b/tmp/techplan` (`fuzz.py`, `fuzz2.py`, `fuzz3.py`, `fuzzeq.py`, `mut.py`, `mutmono.py`). They are not in the
  repository. The only `mutate.py` in the repository is `rux/vfy/mutate.py`, which changes compiled programs, not certificates.
- A change does not always make a certificate wrong. A larger factor on a fact can still give a contradiction, and the text after `at` has no meaning.
  So "both must refuse" cannot be asked of every random change. Two classes:
  1. Wrong for certain. The mutation comes with a reason that does not use a checker: values for all names that satisfy every hyp and make the goal
     negative; or a broken structure (a rule that names itself or a later obligation, a missing induction hypothesis, a second declaration of a name,
     a monomial with another pair). Both checkers must refuse.
  2. Unknown. Both checkers must give the same verdict.
- For class 1 the values must also fit the declarations: a product has the value of its product, a spec fn the value of its recurrence, a cell the
  value of a memory that performs the stores.
- Acceptance test: class 1: every mutant refused by both. Class 2: no difference. Every rule has at least 100 mutants of class 1. The 123 stored
  mutants are refused by both.
- The test must be able to fail: for each rule, a copy of the cross-checker with one condition removed must be caught by at least one mutant.

### P4. The gate

- Entry condition: P3 accepted.
- Deliverable: `rux/check_crosskernel.sh`. It runs P2 on all files, P3 with the fixed seed, and the bridge checks of A.5. It prints counts in the
  style of the other gates and exits with 1 on any difference, any "unsupported", and any count below the stored one.
- Acceptance test: green on the branch; red for three trials: a Rux kernel with one condition removed, a cross-checker with one condition removed, a
  generated file with one store line removed (for a program inside the bridge of A.5).
- The gate may take about a minute, so files are checked in parallel and equal contents are checked once.
- After P4, a change of a kernel rule is one commit series: specification, then both checkers.

### P5. Optional: Lean proof of the core rules

- Entry condition: P4 has been green while the rules did not change, and the user asks for it.
- Starting point: the Lean project `tools/lean/` in this repository already has statements and proofs about the rules (`RulSem/Kernel`: R1, R2 with
  R12, R3, the pair form of R3, R4, R5, R9, R10, R11, R14, R15, R16; `RulSem/Sound.lean`). No `sorry` and no `axiom` line was found in `RulSem`
  (searched, not built, for this plan).
- What is missing is the step from a rule to a program that checks it: a checking function in Lean that reads a parsed certificate, and the theorem
  "if it answers accepted, the goal follows from the hyps".
- Deliverable: that function and theorem for R1 and the declarations first; then the other rules.
- Acceptance test: the Lean function gives the same verdict as the cross-checker on the files of P2 that use only the covered rules; no `sorry`; the
  axioms used are listed.
- This proves the Lean function, not the Python one. The Python checker stays connected to it by comparison.

## A.5 Bridge checks for the facts of the generator

A certificate rests on facts that the kernel takes as given. Three kinds of check are possible:

- Derived: the cross-checker computes the fact from the certificate.
- Compared: the two checkers print what they understood, and the gate compares the text. This finds different readings of a line. It does not find a
  wrong line.
- Listed: a separate Python file, `tools/crosskernel/bridge.py`, reads the Rux source with its own reader and lists what must be there. The gate
  compares the list with the certificate.

`check.py` does not import `bridge.py`. The checker must stay small, and the reader of the source is the larger and less certain part.

| Fact | Derived from the certificate | Compared with the Rux kernel | Listed from the source | Still trusted |
|---|---|---|---|---|
| `mono` | the pair from the name; one meaning per name; no cycle | the printed line | nothing | that an expression `a*b` of the program became the product of a and b. A generator that writes a*a everywhere was not caught in one test (`techplan/notes.md`, item 5) |
| `spec`, `src` | the two lines are equal | the printed lines | the recurrence of each `spec fn` in the source | nothing more, for a `spec fn` that the bridge can read |
| `app` | one meaning per name; no cycle | the printed line | nothing | that the argument is the one in the program |
| `cell` | versions; no cycle; the case fact of each use | the printed lines | nothing | that the cell is the read of the program |
| `store` | one store per region and version; no gap in a chain | the printed lines | for a function without branch, loop, call, lease or move: the number, order and region of the stores | the index and the value; all other functions |
| `rapp` | the sum over the declared cells | the printed line | nothing | that the spec fn sums this region |
| hyp `cell` | the earlier obligation of R14 or R15, and its case fact | the verdict | nothing | only what `cell` and `store` leave |
| hyp `req` | nothing | the list of `assume` lines | each call has as many obligations as the `requires` of the called function has parts | the form of each one |
| hyp `ens` | nothing | the list of `assume` lines | each `return` has the obligations of each `ensures` | the form of each one |
| hyp `inv` | nothing | the list of `assume` lines | each `invariant` has obligations on entry, at the end of the body and at each `continue` | the form of each one |
| hyp `guard` | nothing | the printed line | nothing | that the path has this condition |
| hyp `ssa` (values of variables, operators, lengths) | nothing | the printed line | nothing | all of it. Tested only by running random accepted programs with every run-time check on |
| `goal`, `at`, `what` | nothing | the printed line | each region access of the source has its two obligations at its position | the form of the goal |

Rules for the bridge:

- When a program has something `bridge.py` does not know, the result is "not bridged", never "ok". The gate prints how many programs were bridged, and
  that number may not fall.
- D-P98 warns that a check of only a part of the `store` lines "would look like a guarantee". The table answers the warning by naming what stays
  trusted. The gate prints the same words. If that is not acceptable to the user, drop the `store` row of the "listed" column; the rest does not
  depend on it.
- Acceptance test: for each entry of the "listed" column, a generator broken on purpose, which leaves out one such line or obligation in a program
  that both kernels accept, turns the gate red. For each entry of the "still trusted" column the plan expects that a broken generator is not caught;
  one example of each is recorded, so that nobody reads the gate as more than it is.

## A.6 Acceptance of Part A as a whole

1. No difference of verdict on all tracked and generated files.
2. All class 1 mutants refused by both.
3. Each rule condition removed from either checker is noticed by the gate.
4. The cross-checker is much smaller than the Rux kernel. Target: at most 1200 lines for `check.py`. This is a target, not an estimate from code. If
   it is passed, the reason is written down.
5. `check.py` uses only the standard library, runs no other program and reads no file except its input.
6. No file of the Rux toolchain changes in P0 to P4, except fixes of faults that the comparison finds. Such a fix is a separate commit with its own
   mutant.

## A.7 What Part A does not prove

- That an accepted program is safe. That needs the trusted facts of A.5 and a meaning of Rux programs.
- That the obligations are complete. The bridge counts them for the program forms it knows.
- That the Rux compiler produces the right machine code.
- That a rule is sound. The comparison would not find a rule that is written wrongly in the specification. P5 is for that.

# Part B. Ghost functions and cost

## B.0 What exists today

- The verifier already computes a step count. `vfy --summary` prints `cost=STEPS,DEPTH,UNITS,STACK,REGION` or `cost=none`. In
  `rux/golden/check/summary.txt` 294 lines have `cost=none`; the others have numbers. It counts operations of the compiled program, multiplies
  loop bodies by the constant bound plus 1, takes the larger branch, and for a call through a function table takes the largest member
  (`vf::cost_node`, `vf::cost_end`, `vf::cost_calli` in `rux/vfy.rux`).
- That number is one constant for the whole program. It cannot say `3 * n + 4`. Part B adds a clause that depends on the arguments. The units differ,
  so the two numbers are not compared.
- `spec fn` is already a ghost function: no code, allowed only in contracts (D-M28).

## B.1 Ghost functions in the core

Four functions: `ilog2`, `pow2`, `min`, `max`, all on whole numbers of any size.

| Function | Value | Outside its natural range |
|---|---|---|
| `pow2(k)` | 2 multiplied k times, for k >= 0 | no law speaks about k < 0 |
| `ilog2(n)` | the largest k with pow2(k) <= n, for n >= 1 | 0 for n <= 0 |
| `min(a, b)` | the smaller | always defined |
| `max(a, b)` | the larger | always defined |

Rules:

- They are allowed only in `requires`, `ensures`, `invariant`, `cost`, and the `iterations` clause of B.3. A call in a body is refused, as for a `spec
  fn` today.
- They are erased before code generation. The compiled program of a source with and without a ghost clause must be the same bytes, apart from the
  run-time checks of ordinary clauses.
- A contract part with a ghost function has no run-time check. This is already so for a `spec fn`. Consequence: when the program is not proved,
  nothing checks that part. So a function with a ghost part in a contract must be proved, or the build is refused.
- The words are not reserved: `min` and `max` are already used in region declarations. They have the ghost meaning only as a call inside a contract. A
  program function with one of these names, called in a contract, is refused with a message.
- No logarithm on `f64`. It rounds, it has special values, and the kernel has no facts about `f64` (D-P80 removed them, because they were wrong for
  one special value).

Why not a library: the kernel must know what the functions mean, or it can prove nothing about them. A library function called in a contract would be
a black box; accepting its description without proof would make the library trusted code. A library that runs (for example a real integer logarithm)
can come later as ordinary code with an ordinary contract: `ensures result == ilog2(n)`.

## B.2 The laws

### B.2.1 Fewer laws than expected

`pow2` needs no new law. The kernel already accepts the recurrence as a `spec fn`: `spec pow2 2 0 0 1 2` says f(n) = 2*f(n-1), f(0) = 1, f(1) = 2, and
rule R9 unfolds it. Measured: a certificate for "pow2(k) >= 1 for every k >= 0", written by hand in the shape of `packages/math/fib_nonneg.oblig`, is
accepted by the Rux kernel of today (`proved 5`).

`max` needs no law of its own: `max(a, b)` is written as `a + b - min(a, b)` by the generator.

### B.2.2 The laws that the kernel accepts without proof

| Law | Exact statement | Condition |
|---|---|---|
| N1 | min(a, b) = a | a <= b |
| N2 | min(a, b) = b | b <= a |
| L0 | ilog2(n) >= 0 | none |
| L1 | pow2(ilog2(n)) <= n | n >= 1 |
| L2 | n + 1 <= 2 * pow2(ilog2(n)) | n >= 1 |

The condition of a law must be a hyp of the obligation that uses it. The kernel does not look for it.

L1 and L2 speak about `pow2`. A program may define its own `spec fn pow2` with another recurrence. So the kernel must check that the function used in
L1 and L2 has exactly the line `spec pow2 2 0 0 1 2`; without that check a program could join the laws to another function and prove something false.
This needs its own mutant.

### B.2.3 Laws that follow

These are wanted in proofs. They must be certificates in `packages/math`, checked by both checkers, not additions to B.2.2.

| Law | Exact statement | Condition |
|---|---|---|
| P2 | pow2(k) >= 1 | k >= 0 |
| P3 | pow2(k) <= pow2(k + 1) | k >= 0 |
| P4 | k + 1 <= pow2(k) | k >= 0 |
| L3 | k <= ilog2(n) | n >= 1, k >= 0, pow2(k) <= n |
| L4 | ilog2(n) <= k | k >= 0, n + 1 <= pow2(k + 1) |
| L5 | ilog2(a) <= ilog2(b) | a <= b |
| L6 | ilog2(n / 2) = ilog2(n) - 1 | n >= 2 |
| N3 | min(a, b) <= a and min(a, b) <= b | none |
| N4 | c <= min(a, b) | c <= a and c <= b |

Two conditions are easy to lose. L4 without k >= 0 is false: for n = 0 and k = -1, pow2(0) = 1 is at least n + 1 = 1, but ilog2(0) = 0 is not <= -1.
The earlier conversation stated L4 without it. L6 is false for n = 1: the left side is 0 and the right side is -1.

Open risk: only P2 was tried. L3 needs "pow2 grows" between two different variables, one of which is ilog2(n). Rule R11 replaces a variable only by a
name, and the pair form of R3 refuses an argument that holds another ghost value (README, R3 and R11). A derivation may need an extra name for
ilog2(n). If L3 or L4 cannot be derived with the rules of today, making it a law of B.2.2 is a new decision, not a detail of the implementation.

### B.2.4 Checking the laws

1. Enumeration. `tools/crosskernel/laws.py` holds each law as a condition and a statement, and computes the functions directly from their
   definitions. Ranges: n from -64 to 65536, k from 0 to 17, a, b and c from -20 to 20. A trial of this for the plan found every law above true on
   these ranges.
2. Mutation. For each law, wrong versions must be caught: a condition removed, a constant moved by 1, <= turned into <, a side doubled. In the trial
   `n + 1 <= pow2(ilog2(n))` and `pow2(ilog2(n)) <= n - 1` failed at n = 1, and L4 with `n <= pow2(k + 1)` failed at n = 2, k = 0.
3. One statement, two uses. The table in `laws.py` and the law code in `check.py` are compared: every instance that `check.py` accepts for small
   numbers must be true by direct computation. Otherwise the enumeration would test a table that nobody uses.
4. The same instances go to the Rux kernel. Both must accept the true ones and refuse the wrong ones.

Risks, which these tests do not remove:

- Enumeration sees small values only. A law that is false for the first time above 65536 passes. For the five laws of B.2.2 the answer is a short Lean
  proof of each; recommended before the first release with cost clauses, even if P5 is not done.
- A law can be true and used wrongly: a wrong argument, a missing condition. Points 3 and 4 are for that.
- Integers of the certificate are limited to 2^24 (README). So pow2 of a constant above 24 cannot be written as a number. A proof with larger values
  must keep pow2 as a name.

## B.3 The cost clause

### B.3.1 Syntax, a sketch

```rux
fn NAME(PARAMETERS) -> TYPE
  requires E
  ensures E
  cost E

while C @bound(N) iterations K <= E invariant E {
  BODY
}
```

- `cost E`: E is a whole-number expression over the parameters, constants and ghost functions. It uses the values of the parameters at entry. Claim:
  every run of the function that starts with its `requires` true takes at most E steps. E is computed as a mathematical integer, never at run time.
- `iterations K <= E` is new in this plan and not in the request. The reason is in B.3.3. K is a ghost name for the number of completed iterations; it
  may be used in the invariant. E uses only values that the loop does not change.

### B.3.2 Counting rules

| Program text | Steps |
|---|---|
| a statement: `let`, `var`, assignment, store, expression, `return`, `break`, `continue` | 1, plus the calls inside it |
| a call | the `cost` of the called function, with the arguments put in |
| `if` | 1, plus the calls in the condition, plus the larger of the two branches (0 for a missing `else`) |
| `switch` | 1, plus the calls in the selector, plus the largest arm |
| `while`, `loop` | 1 for the statement, plus iterations * (body + 1) |
| calls in the condition of a `while` | counted (iterations + 1) times |
| a block | the sum of its statements |
| `requires`, `ensures`, `invariant`, and calls inside them | 0 (see B.4) |

The two rules of the request, "1 per statement" and "loop = iterations * (body + 1)", are both kept. The loop is a statement, so it costs 1. That 1
pays for the last test of the condition, the one that is false. Each iteration pays 1 for its own test. `&&` and `||` always evaluate both sides
(`rux-semantics-l0.md` section 5), so calls on both sides count.

The count is an upper bound. A run that stops early, by `break`, `return` or a trap, takes fewer steps. Statements after a `return` in the same block
may be counted or not; the plan counts them, because it is simpler.

Not costed in the first version, so refused in a function with a `cost` clause:

- `new`, `grow`, `free`, copies of data, and system calls. Each is one statement, but it can do work that grows with a size: `new(R, n)` writes n
  zeros. A count of 1 would hide that.
- threads, channels, coroutines, foreign functions.
- a loop without `@bound`.

### B.3.3 The bound of a loop, and a correction

The request takes the number of iterations from `@bound`. Two measured facts limit this:

- `@bound(n)` with a parameter does not build. The generator writes obligations for it, but the assembler stops with `unknown or forward-referenced
  const symbol 'n'`. The bound must be a literal or a constant. All loops of the earlier conversation used `@bound(n)`.
- With `@bound(N)` a loop runs at most N iterations, and one more ends the program with exit code 70 (measured with N = 1: one iteration ends
  normally, two give 70). So N is always a safe number of iterations, even without a proof.

So there are two ways:

1. Without an `iterations` clause: iterations = N. No proof about the loop is needed. The cost is a constant. With `@bound(1000)` the sum of B.5 costs
   at most 3004 steps for every n; `cost 3 * n + 4` is refused.
2. With `iterations K <= E`: iterations = E. New obligations: E >= 0 on entry; and at the start of the body, with K completed iterations and the
   condition true, K + 1 <= E. K is 0 on entry and grows by 1 at the end of the body and at each `continue`.

For a loop that counts by 1 from a constant, the generator already derives facts about the counter. It can add `K = i - start` as an invariant that
the kernel checks.

### B.3.4 Who counts, and what is checked

The generator counts, because it reads the program. The kernel must not accept a bare total, or the count would be one more trusted number. So the
generator writes the shape of the function into the certificate, and the checkers compute the total themselves.

Sketch of the new lines, one per part of the function, inner parts first:

```
cost NAME one
cost NAME seq A B
cost NAME alt A B
cost NAME loop A E
cost NAME call F ARGUMENTS
costof F NAME E
```

- `one` is a single step. `seq` adds. `alt` is the larger of two. `loop` is 1 + E * (A + 1). `call` is the clause of F with the arguments put in.
  `costof` states that the function F has the part NAME as its body and the clause E.
- Each part has a claimed upper bound U, a linear form that may contain products. For each part there is an ordinary obligation, proved by the
  existing rules: for `seq`, U - U(A) - U(B) >= 0; for `alt`, two of them; for `loop`, U - 1 - E * (U(A) + 1) >= 0.
- What the kernel checks: that the goal of each obligation is exactly the one that the line asks for, with the product expanded as rules R13 and R16
  already do; that every part has its obligations; that U(A) and E of a loop do not contain K; and that the last obligation is E(clause) - U(body) >=
  0.
- What the kernel does not check: that these lines describe the program, and that the other names in U(A) and E keep their value during the loop. This
  is the same kind of trust as for the `store` lines.

The Python side does two separate things. `check.py` recomputes the totals from the lines, with the same rules, written separately. `bridge.py` reads
the Rux source, counts the statements, branches, loops and calls itself, and compares its tree with the `cost` lines. The second one is the only check
that the tree is the program. It is easier than the check of the stores, because it needs the shape of the text only, not the state of memory. A
program that `bridge.py` cannot read is "not bridged", as in A.5, and its cost is reported as resting on the generator.

The kernel is at its size limit. It has 3997 lines and D-P50 sets 4000, "the final level". Five laws and the cost lines do not fit. See question 5 in
Part D.

## B.4 Calls

- A caller uses the `cost` clause of the called function as a given fact, like its `ensures`, and must prove its `requires`, as today. The called
  function proves its own clause from its own body. Bodies are never opened at a call.
- In a function with `cost`, every called function must have `cost`. Otherwise the build is refused with the name of the function. No default is
  assumed.
- The clause of the called function speaks about its parameters. At the call the arguments are put in. In a loop an argument can change with each
  iteration; then the bound of the call must be an expression that does not change, proved from the facts of the loop. A clause that is not a constant
  therefore needs an extra obligation: clause(arguments) <= the bound used for the body.
- Clauses must not be used in a circle. If f calls g and g calls f, each clause would assume the other. The checkers order the functions by their
  calls and refuse a circle, except as follows.
- Recursion. It needs `@depth(N)` on the function. `@depth` limits the number of frames on the stack, not the number of calls. So the total is not "N
  times a step cost" in general. A function that calls itself twice has a run with depth 10 and 177 calls (the usual Fibonacci recursion with argument
  10, computed for this plan). The earlier conversation gave `cost 4 * depth` as the example; it holds only when each run of the body makes at most
  one call to itself. First version: a function may call itself at most once on each path, not inside a loop, and circles through other functions are
  refused. Then total <= N * (cost of the body without the call to itself). A proof by a decreasing argument (`cost 4 * n + 1` for a recursion on n)
  needs an induction and is left out.
- `@depth` works on the x64 backend and in the interpreter; the aarch64 and wasm backends refuse it by name (`highlevel.md`). The clause changes
  nothing there.
- Calls through a function table (`fntable`). The called function is not known when the program is compiled. First version: refused in a function with
  `cost`, with a message. Later: the largest clause over all members of the table, when every member has one. The verifier does this for its constant
  count already. See question 3 in Part D.
- Calls inside `requires`, `ensures` and `invariant` cost nothing in this model. This is a rule of the model, not a fact about the running program.
  The earlier conversation said that these calls are not executed. That is wrong: `rux-proof.md` D-P77 says that a proved program leaves out only the
  checks of `requires`; the checks of `ensures` and `invariant` run. Measured on a counting loop to 1000 with one invariant and one `ensures`: the
  verifier counts 10019 operations without contracts and 24040 with them, when built as a proved program. The message of the tool must say "without
  contract checks".

## B.5 Examples, counted by hand

The source is the earlier conversation of 2026-12-26. Each count was made by hand with the table of B.3.2 and then compared with a small program that
counts step by step. The syntax is the sketch of B.3, so none of these programs compiles today. The examples use a region `a` of `i64` that is
declared elsewhere and is long enough.

### B.5.1 Sum of an array

```rux
fn sum(n: i64) -> i64
  requires 0 <= n && n <= 1000
  cost 3 * n + 4
{
  var s = 0
  var i = 0
  while i < n @bound(1000) iterations k <= n invariant k == i {
    s += a[i]
    i += 1
  }
  return s
}
```

| Part | Steps |
|---|---|
| two `var` | 2 |
| body of the loop | 2 |
| loop | 1 + n * (2 + 1) = 3n + 1 |
| `return` | 1 |
| total | 3n + 4 |

Compared for n from 0 to 1000: equal.

What was changed: the formula 3n + 4 was right, but its explanation was not. It listed 2 steps, 3 per iteration and 1 for `return`, which adds up to
3n + 3. The missing step is the last test of the condition. `@bound(n)` became `@bound(1000)`, and the `iterations` clause was added; without it only
`cost 3004` can be proved. The conversation also had an unfinished invariant (`s == ...`), which the cost does not need.

### B.5.2 Pairs

```rux
fn pairs(n: i64) -> i64
  requires 0 <= n && n <= 100
  cost 3 * n * n + 4 * n + 4
{
  var c = 0
  var i = 0
  while i < n @bound(100) iterations k <= n invariant k == i {
    var j = 0
    while j < n @bound(100) iterations q <= n invariant q == j {
      c += 1
      j += 1
    }
    i += 1
  }
  return c
}
```

| Part | Steps |
|---|---|
| inner loop | 1 + n * (2 + 1) = 3n + 1 |
| body of the outer loop | 1 + (3n + 1) + 1 = 3n + 3 |
| outer loop | 1 + n * (3n + 3 + 1) = 3n^2 + 4n + 1 |
| two `var` and `return` | 3 |
| total | 3n^2 + 4n + 4 |

The conversation claimed 3n^2 + 2n + 3. That is wrong: it is below the real count for every n.

| n | claimed | counted |
|---|---|---|
| 0 | 3 | 4 |
| 1 | 8 | 11 |
| 2 | 19 | 24 |
| 100 | 30203 | 30404 |

It is also wrong when the last test of each loop is not counted; the total is then 3n^2 + 3n + 3. The claim lost, in each outer iteration, the test of
the outer loop and the last test of the inner loop, and at the end the last test of the outer loop. This clause is the first red test of the phase for
nested loops: it must be refused.

The conversation also said that the product n * n can be handled only because n has a constant bound. For this clause that is not the reason: n * n is
one name for the kernel, the two sides have the same terms, and the difference is 0. A constant bound is still in the example because `@bound` must be
a constant. A bound on a factor, or rule R16, is needed when the two sides are not the same products, for example when the inner loop runs i times and
the clause says n.

Without `iterations` clauses the constant total is 1 + 100 * (1 + 301 + 1 + 1) + 3 = 30404, the value of the clause at n = 100.

### B.5.3 Binary search (not supported yet)

```rux
fn search(key: i64, n: i64) -> i64
  requires 0 <= n && n <= 1000000
  cost 4 * ilog2(n) + 8
{
  var lo = 0
  var hi = n
  while lo < hi @bound(20) iterations k <= ilog2(n) + 1
    invariant 0 <= lo && lo <= hi && hi <= n && (hi - lo) * pow2(k) <= n {
    let mid = (lo + hi) / 2
    if a[mid] < key {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  return lo
}
```

| Part | Steps |
|---|---|
| body: `let`, then `if` with one assignment | 1 + (1 + 1) = 3 |
| loop | 1 + (ilog2(n) + 1) * (3 + 1) = 4 * ilog2(n) + 5 |
| two `var` and `return` | 3 |
| total | 4 * ilog2(n) + 8 |

Number of iterations: with s = hi - lo elements left, one iteration leaves s / 2 rounded down, or s minus that minus 1, which is not more. So at most
ilog2(n) + 1 iterations for n >= 1, and none for n = 0. Compared for every n from 0 to 1,000,000 with the worst choice at each iteration: equal for n
>= 1, largest value 20. So `@bound(20)` is exactly enough. For n = 0 the count is 4 and the clause gives 8.

What was changed. The conversation claimed `20 * ilog2(n) + 10`. It holds for n >= 1 but is about five times too large, and it had no meaning for n =
0 while `requires` allowed it. It also could not be proved as written: `@bound(20)` gives the constant 2 + 1 + 20 * 4 + 1 = 84, which is larger than
the clause for every n below 16.

What is needed, and what was tried for this plan:

- `ilog2` with the laws L0, L1, L2 and the derived law L3.
- The halving invariant `(hi - lo) * pow2(k) <= n`. With s and t for the sizes before and after an iteration: from 2t <= s and s * pow2(k) <= n
  follows 2t * pow2(k) <= n. From s >= 1 follows pow2(k) <= n, and L3 gives k <= ilog2(n), so k + 1 <= ilog2(n) + 1. The two product steps were
  written by hand as certificates of rule R16, and the Rux kernel of today accepts them (`proved 2`). With t <= s in place of 2t <= s it refuses the
  first one.
- A generator that finds these certificates. It does not exist.
- The ordinary invariant first. Measured: with `invariant 0 <= lo && lo <= hi && hi <= n` and no cost at all, the program is refused today, with three
  messages that the invariant may not be preserved. A likely reason is that a variable assigned in both branches of an `if` loses its facts after it
  (`empbiz/notes.md`); this was not investigated further. So binary search needs work on ordinary proofs before it needs logarithms.

### B.5.4 A loop that calls a function

```rux
fn get(i: i64) -> i64
  requires 0 <= i && i < 1000
  cost 1
{
  return a[i]
}

fn total(n: i64) -> i64
  requires 0 <= n && n <= 1000
  cost 4 * n + 4
{
  var s = 0
  var i = 0
  while i < n @bound(1000) iterations k <= n invariant k == i {
    s += get(i)
    i += 1
  }
  return s
}
```

| Part | With `cost 1` on `get` | With `cost 3` on `get` |
|---|---|---|
| `s += get(i)` | 1 + 1 = 2 | 1 + 3 = 4 |
| `i += 1` | 1 | 1 |
| loop | 1 + n * (3 + 1) = 4n + 1 | 1 + n * (5 + 1) = 6n + 1 |
| two `var` and `return` | 3 | 3 |
| total | 4n + 4 | 6n + 4 |

What was changed:

- The conversation gave `get` the clause `cost 3`. Its body is one `return`, so 1 step. `cost 3` is true but not tight, and every caller pays for the
  difference: 6n + 4 in place of 4n + 4. The caller sees the clause, not the body.
- The clause of `total` was `5 + n * (get_cost + 3)`. It holds, with 1 step to spare: 6n + 5 against 6n + 4. The name `get_cost` was never defined.
  This plan writes the number. Naming the cost of another function in a clause could be added later.
- `get` had `ensures 0 <= result`. Nothing says that the elements of `a` are not negative. Measured: the kernel refuses it (`ensures may not hold at
  this return`). It was removed. Without it both functions are accepted today, without the cost parts.

### B.5.5 The example from the employee program

The conversation gave a function `find_all` with `cost 40 * page::SIZE * 1000000 + 100`. There is no function `find_all`; the loop with the bound
1000000 is in `scan` (`examples/employee/employee.rux`). With `page::SIZE` = 8 the clause is 320,000,100, above the limit of 2^24 = 16,777,216 for one
number of a certificate. So it cannot be written today. The factor 40 had no count behind it. The function also makes system calls, which B.3.2
refuses. The point of the example stays right: a cost clause makes a careless `@bound` visible. It is not a target of this plan.

## B.6 What is not proved

- Real time. A step is a statement, not a clock cycle. `x = y` and a long expression are both one step.
- Memory effects: cache, page faults, the disk. Waiting for input, other programs, or locks.
- The code that the compiler produces. Optimisation can change the number of machine instructions in both directions.
- The cost of contract checks that stay in the program (B.4).
- That a clause is tight. `cost 1000000` is true for every example above.
- Average cost, and cost spread over many calls.
- That the program finishes with the right answer. A run that ends with exit code 70 also stays below its clause.
- That the cost lines describe the program, when the bridge cannot read it.

# Part C. Order and gates

## C.1 Order

Part B starts only after P4 of Part A. The cross-checker must know every law before the Rux kernel uses one, and an error of the cost rules must not
be mixed with an error of a new checker.

| Phase | Entry condition | Red test first | Accepted when |
|---|---|---|---|
| P0 specification | plan approved; author has not read `oblig.rux` | the list of line kinds and rules without a section | section A.4, P0 |
| P1 linear arithmetic | P0 | a verdict list that fails without the checker | section A.4, P1 |
| P2 agreement | P1 | the comparison reports "unsupported" for each missing rule | no difference on all files |
| P3 wrong certificates | P2 | a checker with a removed condition is not yet caught | all class 1 mutants refused by both; every removed condition caught |
| P4 gate and bridge | P3 | three broken tools give a green result, because the gate does not exist | the three trials are red, the branch is green |
| P5 Lean, optional | P4, and the user asks | the theorem stated without proof | same verdicts; no `sorry` |
| C1 laws on paper and by enumeration | P4; questions 2, 4 and 5 of Part D answered | wrong laws that `laws.py` does not yet catch | every law true on the ranges; every wrong version caught |
| C2 laws in both checkers | C1; the decision about the size of the kernel | certificates that use a law are refused; the mutant with another `pow2` | both checkers agree on true and wrong instances; derived laws in `packages/math` |
| C3 ghost functions in the language | C2 | a contract with `min` does not compile; a call in a body must be refused | the program bytes do not change when a ghost clause is added; an unproved ghost clause stops the build |
| C4 cost without loops | C3; question 3 answered | a clause that is 1 too small; a called function without a clause; a call through a table | right clauses accepted, clauses 1 too small refused, by both checkers; the bridge catches a removed statement |
| C5 cost of one loop | C4 | `cost 3 * n + 3` for the sum must be refused; `3 * n + 4` without `iterations` must be refused | B.5.1 and B.5.4 accepted; `cost 3004` accepted without `iterations` |
| C6 nested loops | C5 | the earlier claim `3 * n * n + 2 * n + 3` must be refused | B.5.2 accepted |
| C7 recursion with `@depth` | C5 | two calls to itself on one path must be refused | a function with one call to itself accepted with N * body, refused with 1 less |
| C8 logarithm | C6; the ordinary invariant of binary search is proved | `4 * ilog2(n) + 7` must be refused | B.5.3 accepted |

C7 does not depend on C6. C8 may stop at a report when L3 cannot be derived.

A test that all phases C4 to C8 share: run the program in a counting interpreter with random arguments, and compare the count with the clause. A count
above an accepted clause is a fault. The interpreter follows the table of B.3.2 and is part of the test, not of the proof.

## C.2 Work rule for every phase

1. The red test is committed first, and its failure is recorded.
2. The change.
3. The acceptance test of the phase, then all gates below.
4. A phase that would have to change a count below stops and reports.

## C.3 Counts that must not change

| Gate | Count |
|---|---|
| bootstrap | stage 2 equals stage 3 |
| `rux/tests/attack/run.sh` | 643 pass |
| `rux/tests/attack_div/run.sh` | 146 pass, and the 4 known lines `bounded_inline_two_recv`, `bounded_loop_move_recv`, `bounded_task_two_recv`, `diverge_thrspawnloop_01_forever` |
| `check_proof` | 433 pass |
| `check_vfy` | 685 mutants and 27 Rux mutants, all the same |
| `check_x64` | 291 the same |
| `check_cli` | 115 the same, 15 unsupported |
| `check_m7` | all pass |
| `check_rux` | 624 pass |
| `check_modules` | 54 pass |
| `check_employee` | 20 pass |
| `check_employee_rules` | 59 pass |
| `check_arena`, `check_arena_grow` | ok |
| `check_oblig_cache` | 12 pass |
| `check_rulc_src` | 20 pass |
| `check_jumps` | 93 pass |
| `check_summary` | 17 refused as expected; also 1052 the same and 0 different |
| `check_rux_comments` | ok; it must run in the real worktree, because it reads the git history |
| `check_tier0` | 30 the same |
| `check_wasm` | 50 the same |
| `rux/tests/shared/run.sh` | 4 pass |

These are the counts of the existing cases. New tests of Part A live in `check_crosskernel.sh` and those of Part B in a new `check_cost.sh`, so the
counts above stay as they are. Two exceptions are foreseen, each to be listed with its reason in the commit:

- C2 adds certificates to `packages/math` and mutants for the laws. If they are placed where `check_proof` finds them, its count grows by exactly the
  number of new files. No old case may change.
- C2 or C4 can change the size of the kernel binary. Expected outputs that hold such a size must be named one by one.

An expected output may change only when the old one records something that a new rule makes wrong. Each changed file is listed with its reason.
Programs without a ghost function and without `cost` must give the same `.oblig` bytes and the same compiled bytes before and after every phase of
Part B. That is checked on all generated files of P2.

# Part D. Questions for the user

1. Python or Rust for the cross-checker? Recommendation: Python. It is shorter to audit, its integers cannot overflow, and the time is not a problem
   at this size. Rust would be right if the checker had to run inside every build; it does not.

2. May ghost functions appear in the `ensures` of a public function? Recommendation: yes, for a program that is proved. The caller gets the fact as
   from any `ensures`. Two conditions: the build is refused when the function is not proved, because a ghost part has no run-time check; and a
   function exported from a `--shared` library may not have one, because `rulc` writes no obligations for such a library and the caller may be code
   that the kernel never saw.

3. How to treat calls through a function table in a cost? Recommendation: refuse in the first version. Later take the largest clause over all members,
   when each member has a clause. Refusing is safe and simple. The largest member needs clauses with different parameters to be compared, which `max`
   can express only after C3.

4. Should Part B start before P4? Recommendation: no. Both parts change what a certificate may contain. If they run together, a difference between the
   checkers can come from the old rules, the new laws or the cost lines, and it is hard to tell which. The earliest useful piece, the table of laws,
   is already in B.2.

Two more questions came up while writing:

5. The Rux kernel has 3 free lines below its limit of 4000 (D-P50). Part B needs more. Choices: raise the limit for this purpose; or move rules out to
   make room; or let only the cross-checker know the laws. Recommendation: raise the limit once, after P4, by a number measured in a trial, and at
   most 300 lines for each rule as D-P17 says. The third choice is bad: a single checker would then decide, which is what Part A is meant to end.

6. Is the extra clause `iterations K <= E` accepted? Recommendation: yes. Without it every cost is a constant, because `@bound` takes only constants.
   The other choice is to allow a variable in `@bound`; that changes the compiled program and the verifier, for a fact that only the proof needs.

## Decisions taken (recorded by the lead, approved by the user)

- Q2: ghost functions may appear in the `ensures` of a public function, only in a program that is proved; not in a function exported from a `--shared` library.
- Q3: a call through a function table has no cost in the first version: it is refused.
- Q4: Part B starts after P4 of Part A. Done (`63fddcef`).
- Q5: the kernel limit of 4000 lines is NOT raised. New code goes into separate files under rux/proof/ of at most 1500 lines each.
  Later the user set 2000 lines for `.rux` files. Whether the 1500 lines here stay is a DECISION FOR THE USER: U3 in `plan-history.md`, section 1.2.
- Q6: the clause `iterations K <= E` is accepted.
- The laws of the ghost functions come from doc/design/math-library.md (one source), with the names math::min, math::max, math::ilog2, math::pow2. Since 2026-12-28 the hidden functions are written imath::min, imath::max, imath::ilog2, imath::pow2, so that they do not clash with the library that runs (math-library.md, need 4).

# Appendix. Statements in other documents that are out of date

Found while reading. The other documents were not changed.

| Document | Statement | State now |
|---|---|---|
| `rux-semantics-l0.md`, status and section 7 | "No Lean code is written"; the Lean files are "not created" | `tools/lean/RulSem` has 20 Lean files with 5276 lines, and `CORPUS.md` there reports a comparison with 83 programs |
| `rux-semantics-l0.md`, section 8, H2 | the verifier accepts a constant index past the region size, "waits for approval" | closed by D-P75 (`rux-proof.md` section 46) |
| `rux-semantics-l0.md`, sections 2 and 3 | past the limit of the call stack the run traps with 75 | exit code 78; 75 means a blocked program (`highlevel.md`, `doc/rul_spec_v1.md`) |
| `rux-semantics-l0.md`, section 4 | `loop`, `switch`, `continue` and leases are outside the subset | still true of that document's model, but the generator has handled them since D-P86 to D-P95 |
| `rux-proof.md`, status line | "plan. No code in this document" | the document is also the record of the work; most of the plan is built |
| `rux-proof.md`, section 3.3 | the kernel is the only trusted part; target under 600 lines | 3997 lines; the README lists what else is trusted (D-P98) |
| `rux-kernel-general.md`, status and section 4b | draft, not yet recorded in the repository; the kernel has 2850 lines | it is in the repository; 3997 lines |
| `rux/proof/README.md`, list of rules | presented as the format | lacks the syntax of `rapp`, of R15, and of two forms of R9 (section A.4, P0) |
