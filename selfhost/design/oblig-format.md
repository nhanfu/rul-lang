# The `.oblig` format: specification for a second checker

Status: phase P0 of `crosskernel-and-cost.md`, section A.4. Written 2026-12-26 at commit 27662aba of branch `rux-primitives`.
Not yet accepted: the acceptance test of P0 (section 12) has not been run, and section 11 has open questions.

## 0. How to read this document

### 0.1 Sources

The author has not read `selfhost/proof/oblig.rux`, nor any other source file of the kernel, the generator or the verifier. No `.oblig` file was opened and
the kernel was not run.

| Short name | Source | Used for |
|---|---|---|
| README | `selfhost/proof/README.md` | everything |
| D-..., K-..., "section N of the log" | `selfhost/design/rux-proof.md` | everything |
| D-D16 | `selfhost/design/rux-data-types-plan.md`, section 11 | rule R16 only. The README sends the reader there |
| plan | `selfhost/design/crosskernel-and-cost.md` | the purpose, the four verdicts, one example of a `spec` line |

### 0.2 Marks

- A statement without a mark is documented in the sources.
- `[Qn]` after a statement: the sources do not say it, or they disagree. The statement is the reading that this document proposes until question n of section 11
  is answered. A checker written now may follow it, but the answer decides.
- "Not documented" without a proposal: there is no safe guess. See the question named there.

### 0.3 When two sources disagree

The README was not updated after some later decisions. This document takes the later decision `[Q1]`. The places:

| Subject | README | Later decision, used here |
|---|---|---|
| R2 and R12 | the equality is A = B, two names | D-P76: A = L, L any linear form |
| R11 | W is a name; BODY has rule R3 | D-P36: W is a linear form; D-P39: BODY may also have rule R4 |
| R9 base | the argument is 0 or 1; all terms are app atoms | D-P37: any constant argument; D-P39: other names may occur if they cancel |
| `assume` lines | tags `req` and `inv` | D-P83, and the trust table of the README itself: also `ens` |

### 0.4 Words

| Word | Meaning |
|---|---|
| name | a word that stands for one unknown integer |
| linear form, LIN | integer factors times names, plus a constant. Section 2.3 |
| hyp | a linear form that the obligation may take as >= 0 |
| goal | the linear form that the obligation claims is >= 0 |
| this obligation | the one whose rule is being checked |
| BODY, BASE, STEP, child | an earlier obligation that the rule names by its number |
| declared name | a name defined by an `app`, `mono`, `cell` or `rapp` line |
| atom | a declared name that occurs in a linear form |
| region | an array of the program. A version is one state of it |

All arithmetic is over the mathematical integers. Nothing wraps. "Identically zero" means: after adding up, every factor is 0 and the constant is 0.

## 1. The four verdicts

A checker gives exactly one verdict for a file.

| Verdict | When | Output of the Rux kernel | Exit code of the Rux kernel |
|---|---|---|---|
| accepted | the file is well formed, inside the limits, and every obligation is accepted | the `assume` lines, then `proved N` on stdout | 0 |
| refused | well formed and inside the limits, but at least one obligation is not accepted | nothing on stdout; one block for each refused obligation on stderr | 1 |
| malformed | a line does not follow section 2 or a declaration does not follow section 3 | nothing on stdout; `oblig: line L: REASON` on stderr | 1 |
| over a limit | a limit of section 9 is passed | not documented for most limits `[Q2]` | not documented `[Q2]` |

The Rux kernel does not separate the last three by its exit code. The second checker must separate them in its own output.

### 1.1 Order of the checks

1. Read the whole file. The first malformed line, or the first limit passed, gives the verdict and stops the check `[Q3]`.
2. Check the declarations as a set (section 3.7).
3. Check the obligations in file order. A refused obligation does not stop the check: every refused obligation is reported. An obligation that needs a refused one
   is refused too.

### 1.2 Accepted: the output

- One line `assume TAG LIN` for each distinct hyp with the tag `req`, `inv` or `ens` `[Q1]`. Distinct means: another tag or another linear form.
- Then `proved N`, N the number of obligations.
- The order of the `assume` lines is not documented. Proposal: the order of the first occurrence in the file `[Q4]`.

The list contains every such hyp, also one that another obligation proves (D-M17). It is a list of what the proof mentions, not of what is unproved.

### 1.3 Refused: the output

For each refused obligation, with the texts of its own lines:

```
error: WHAT
  --> AT
   | NOTE
   = help: HELP
```

### 1.4 Which fault gives which verdict

Documented:

| Fault | Verdict |
|---|---|
| a linear form that is not canonical | malformed, `linear form is not canonical` |
| a hyp line without a tag or with an unknown tag | malformed, `hypothesis has no known source tag` |
| a certificate number of R1 that is negative | malformed, `certificate coefficient is not a natural number` |
| an integer above 2^24 in absolute value | the kernel stops with `number out of range` |
| more than 4096 obligations | the kernel stops; the log quotes "more than 4096 obligations" |
| a rule condition that does not hold | refused |

Not documented: all other faults. Proposal `[Q3]`:

- A fault that can be seen in one line alone (a missing word, a wrong number of words, an unknown rule, a CASE other than 0, 1, 2, a DIR other than 0, 1) is
  malformed.
- A fault of a declaration (section 3) is malformed. Reason: a refusal block needs the `what`, `at`, `note` and `help` text of an obligation, and a declaration
  has none.
- A fault that needs another line than the one of the rule (a reference to an obligation that is not earlier, a name that is not declared, a wrong number of
  certificate numbers for the number of hyps) is refused.
- A number or a count above its limit is "over a limit".

For the comparison of P2: refused, malformed and over a limit are all "not accepted". A difference between "accepted" and any other verdict is always a
fault. A difference among the other three is a fault of this table until `[Q3]` is answered.

## 2. The text

### 2.1 Lines

- Each line ends with one newline. There are no empty lines, no comments and no spaces at the start of a line.
- Words are separated by exactly one space.
- The text after `at`, `what`, `note` and `help` goes to the end of the line and has no meaning for the check.
- Not documented: a last line without a newline, a carriage return, bytes that are not ASCII, an empty text after `at`, `what`, `note` or `help` `[Q5]`.

### 2.2 Numbers and names

```
DIGIT    = "0" to "9"
NAT      = "0" | ("1" to "9") DIGIT*
INT      = NAT | "-" ("1" to "9") DIGIT*
NAME     = (letter | "_" | "$" | "#") (letter | DIGIT | "_" | "$" | "#")*
```

- `letter` is `A` to `Z` or `a` to `z`.
- No `+`, no leading zero, no `-0`.
- Every INT and NAT has |x| <= 2^24 = 16777216.
- A certificate number is a NAT. It is not an INT.

### 2.3 Linear forms

```
LIN   = "0" | TERMS
TERMS = TERM (" " TERM)* (" " CONST)? | CONST
TERM  = INT "*" NAME
CONST = INT
```

A linear form must be canonical. One that is not is malformed; it is never rewritten:

1. The names are in strictly increasing order of their bytes. So no name occurs twice.
2. No factor is 0. A factor 1 is written: `1*x`, not `x`.
3. The constant is last. It is left out when it is 0.
4. The form without terms and with constant 0 is the single word `0`.
5. At most 15 terms. Proposal: the constant is counted as a term, because the README calls "a plain integer (the constant)" a term `[Q6]`.

Order of bytes: `#` (35), `$` (36), digits, capital letters, `_` (95), small letters. A name that is the beginning of another comes first.

As a hyp or a goal, LIN means the claim LIN >= 0. An equality is two hyps, X and -X. The equality of two linear forms is the equality of their text.

### 2.4 The order of the lines

```
FILE        = DECLS OBLIGATION*
DECLS       = (SPEC | SRC)* APP* MONO* CELL* STORE*
```

- `spec` and `src` first, then `app`, then `mono`, then `cell`, then `store`. All `cell` lines come before all `store` lines.
- Not documented: whether each `src` follows its own `spec` or all `src` lines follow all `spec` lines `[Q7]`.
- Not documented: where the `rapp` lines stand `[Q8]`. They are left out of the grammar above for that reason.
- After the first obligation there are no more declarations.
- A file with no obligation: `proved 0` is mentioned in D-P81, so it is accepted. An empty file is not documented `[Q9]`.

### 2.5 An obligation

```
OBLIGATION =
  "obligation " NAT
  "at " TEXT
  "what " TEXT
  "note " TEXT
  "help " TEXT
  ("hyp " TAG " " LIN)*
  "goal " LIN
  ("pair " LIN)?
  "rule " RULE

TAG = "req" | "inv" | "guard" | "ssa" | "cell" | "ens"
```

- One line for each item, in this order.
- The numbers are 1, 2, 3, ... in file order, without a gap.
- 0 to 64 hyp lines. In rules, hyp number 1 is the first hyp line.
- `pair` occurs only together with rule R3, and then R3 has five numbers (section 5.5).

What the tag means for the check:

| Tag | Source, according to the generator | Listed by `assume` | Checked |
|---|---|---|---|
| `req` | a `requires` of the function | yes | no |
| `inv` | an `invariant`, or an induction hypothesis in a library file | yes | no |
| `ens` | an `ensures` of a called function | yes | no |
| `guard` | a condition on the path | no | no |
| `ssa` | an assignment, a product, a length, an operator | no | no |
| `cell` | a read of a region after a store, or a sum over a region | no | yes, section 6 |

### 2.6 The rule line

```
RULE =
  "R1"  (" " NAT)+
| "R2"  " " NAT " " NAT " " INT " " NAT
| "R3"  " " NAME " " NAT " " NAT
| "R3"  " " NAME " " NAT " " NAT " " NAT " " NAT
| "R4"  " " NAME " " LIN " " NAT
| "R5"  " " LIN " " NAT " " NAT
| "R9"  see section 5.8
| "R11" " " NAME " " NAT " " LIN
| "R12" " " NAT " " NAT " " INT " " NAT
| "R13" " " INT " " LIN
| "R14" " " NAT " " NAT " " NAME " " NAME
| "R15" " " NAT " " NAME
| "R16" " " NAT " " NAT (" " NAT)+
```

- Every other rule word is malformed. R6, R7, R8 and R10 are not rules of the format. "R10" in the log is the general substitution inside R2 and R12 (D-P76).
- In R4 and R5 a LIN is followed by numbers, and a LIN can end with a number. Read these lines from the end: the last word (R4) or the last two words (R5) are
  obligation numbers, the rest is the LIN. Example: in `rule R5 1*v 3 4` the LIN is `1*v`; in `rule R5 1*v -18 3 4` it is `1*v -18`.

### 2.7 The printed form

`oblig --print` prints the file in the form above. For a file that is already canonical the output is the input, byte for byte. The second checker needs the same
function for the comparison of P1.

## 3. Declarations

A declaration is a definition. It gives a meaning to a name; it does not state a fact. A file is judged for every choice of integers for the names that are not
declared. The declared names then have the values that follow from the meaning column.

| Line | Meaning |
|---|---|
| `spec NAME C1 C2 C0 V0 V1` | the function f = NAME: f(0) = V0, f(1) = V1, f(n) = C1 * f(n-1) + C2 * f(n-2) + C0 for n >= 2 |
| `src NAME C1 C2 C0 V0 V1` | the same function as read from the program |
| `app NAME F LIN` | NAME = F(LIN) |
| `mono NAME A B` | NAME = A * B |
| `cell NAME REG VER LIN` | NAME = the element of REG at index LIN in state VER |
| `rapp NAME REG VER LIN` | NAME = REG[0] + ... + REG[LIN - 1] in state VER |
| `store REG V W S LIN` | state W of REG is state V, except that the element at index S is LIN |

### 3.1 `spec` and `src`

Syntax: `spec NAME INT INT INT INT INT`. The syntax of `src` is only given as `src ...`; proposal: the same words after `src` `[Q7]`.

Conditions:

1. For each spec function there is one `spec` line and one `src` line with the same name and the same five numbers.
2. A function name is declared once `[Q10]`.

For a negative argument the function has some value about which no rule says anything. Two equal arguments still give the same value.

### 3.2 `app`

Syntax: `app NAME NAME LIN`. Example: `app fk2 fib 1*k 2` says fk2 = fib(k + 2).

Conditions:

1. The second word is a function declared by a `spec` line `[Q10]`.
2. Section 3.7 holds.

The argument may contain declared names. Some rules refuse that (sections 4.4 and 5.5).

### 3.3 `mono`

Syntax: `mono NAME NAME NAME`.

Conditions:

1. NAME is exactly `mono$LEN$A$B`: the text `mono$`, the number of bytes of A as a NAT, `$`, A, `$`, B. A and B are the second and the third name of the line.
2. Section 3.7 holds.

Example: `mono mono$1$i$size i size`.

LEN is needed because names may contain `$`. A and B may themselves be declared names, for example another product.

The order of A and B is not documented as fixed. A rule that needs the product of x and y accepts a line for (x, y) or for (y, x). What happens when both are
declared is not documented `[Q11]`.

A name that looks like `mono$1$a$b` but has no `mono` line is an ordinary name without a meaning.

### 3.4 `cell`

Syntax: `cell NAME NAME NAT LIN`: atom, region, version, index.

Conditions: section 3.7. The index may be a constant or any linear form. The region name needs no declaration of its own.

### 3.5 `store`

Syntax: `store NAME NAT NAT INDEX LIN`: region, version before, version after, index, stored value.

Conditions:

1. W = V + 1.
2. For each pair (REG, V) there is at most one `store` line.
3. INDEX is one name, or a constant. The log writes the constant form as `store REG V W 0 LIN`. Proposal: the 0 is an example, and any NAT may stand there `[Q12]`.
   An index such as `1*i 1` cannot be written.

A version that no `store` line makes is a state about which nothing is known.

### 3.6 `rapp`

Syntax: `rapp NAME NAME NAT NAT`: atom, region, version, number of elements.

Conditions:

1. The number of elements is a constant from 0 to 16. With 0 the sum is 0.
2. Section 3.7 holds.

The line does not name the spec function that the sum comes from. The rules for spec functions (R9) never see a `rapp` atom.

### 3.7 Conditions on all declarations together

1. A name is declared at most once over all `app`, `mono`, `cell` and `rapp` lines.
2. No declaration depends on its own value.

For condition 2, draw an arrow from each declared name to the names it uses, and refuse the file when there is a circle:

| From | To |
|---|---|
| `app NAME F LIN` | the names in LIN |
| `mono NAME A B` | A and B |
| `cell NAME REG VER LIN` | the names in LIN, and the state (REG, VER) |
| `rapp NAME REG VER N` | the state (REG, VER) |
| state (REG, W) made by `store REG V W S LIN` | S if it is a name, the names in LIN, and the state (REG, V) |
| state (REG, VER) that no store makes | nothing |

The sources name the kinds of chain ("arguments, pairs, indices, store indices and stored values") but not this table. The table follows the history of the
state and not "all stores of the region": `bal[i] = bal[i] - 1` stores a value that uses a cell of the state before it, and with all stores of the region that
ordinary program would be a circle `[Q13]`.

Example of a circle: `cell n bal 1 1*i` and `store bal 0 1 i 1*n 1`. The store makes the state in which n is read, and stores n + 1.

Two different names with the same meaning (two `cell` lines with the same region, version and index) are not mentioned, except that a mutant with the title
"duplicate cell" is refused. Proposal: this mutant repeats the name; two names for one meaning are allowed, because they are harmless `[Q11]`.

## 4. Parts that several rules use

### 4.1 Reference to an earlier obligation

A number that names an obligation must satisfy:

1. It is at least 1 and smaller than the number of this obligation.
2. That obligation was accepted.
3. Its rule is not R3 (in either form) and not R4. Exception: BODY of R11, where it must be R3 or R4.

Reason for 3: an accepted obligation normally holds for all values of its names. One with rule R3 or R4 holds only for VAR >= 0, or for 0 <= VAR < HI.

### 4.2 "Is a hyp of"

"Every hyp of X is a hyp of Y" compares linear forms. Order and repetition do not matter. Proposal: the tag does not matter either `[Q14]`.

### 4.3 Tightening

For a linear form with factors c1 ... ck and constant c:

- d = the greatest common divisor of c1 ... ck; d = 1 when there are no names.
- The result has the factors ci / d and the constant floor(c / d). Floor rounds down, also for negative numbers: floor(-1 / 2) = -1.

It is right because the sum of the terms is a multiple of d. It is used for the certificates of R1, R9 and R16. All other comparisons are exact.

### 4.4 Dependence on a name

A linear form depends on VAR when VAR occurs in it, or when one of its names depends on VAR:

- `app`: its argument depends on VAR.
- `mono`: A or B is VAR or depends on VAR.
- `cell`: its index depends on VAR, or the index or the value of a store of its region does.
- `rapp`: the index or the value of a store of its region does.

This goes to any depth. "A store of its region" is the wording of the README. It includes stores that are not in the history of the version, so it refuses at least
as much as needed `[Q13]`.

VAR itself must not be a declared name, in R3, R4 and R11.

### 4.5 The product of two linear forms

P * Q is computed term by term. A product of two names x and y becomes the name of the `mono` line for the pair, in either order. When there is no such line the
rule refuses the obligation. A name times a constant and a constant times a constant are ordinary.

A partial product above 2^28 in absolute value is refused (D-P78c). Which product is meant is not documented: the text speaks of a product of three integers of the
file `[Q15]`. The second checker needs no such bound for its own arithmetic, but it needs it for an equal verdict.

### 4.6 The image of a linear form under A := L

R2 and R12 use an equality X = 0 to replace a name.

Reading the equality: A is the first name of X, in the order of the text, whose factor is 1. L = A - X: the other terms of X with the opposite sign, and the
constant with the opposite sign.

| X | A | L |
|---|---|---|
| `1*i -1*n` | i | n |
| `1*i -3` | i | 3 |
| `-1*a 1*b -1` | b | a + 1 |
| `2*a -2*b` | none | none |

The image of a linear form F:

- the name A becomes L;
- a declared product whose pair contains A becomes the product of the images of its two names (section 4.5);
- every other name stays, also an `app` or a `cell` whose argument or index contains A;
- the constant stays.

The replacement is done once. L is not searched again for A.

Not documented: a product of products, where A is only inside the inner product `[Q16]`; and what happens when X has no factor 1 but no image is needed `[Q17]`.
The mutant `r10_no_unit` is refused.

### 4.7 The value of a spec function at a constant

F(c) for a constant c >= 0 is computed from the `spec` line: V0, V1, then the recurrence. It is refused when c is negative, when c passes 1024, or when a value on the
way is above 2^24 in absolute value. Example: fib(36) = 14930352 is allowed; fib(37) = 24157817 is refused.

Whether c = 1024 is allowed is not documented, nor whether the partial sums also count `[Q18]`.

## 5. The rules

For each rule: the obligation is accepted when all conditions hold and the check of section 6 holds. H is the number of hyps, h1 ... hH the hyps, g the goal.

Rules that the sources name: R1, R2, R3 (two forms), R4, R5, R9 (three forms), R11, R12, R13, R14, R15, R16.

### 5.1 R1: linear arithmetic

`rule R1 C1 ... CK`

1. K = H + 1.
2. Each Ci is a NAT, at most 2^24.
3. Let ti be hi after tightening, and u be (-g - 1) after tightening. In the sum C1*t1 + ... + CH*tH + CK*u every name has the factor 0, and the constant is
   negative.

Why it holds: if all hyps are >= 0 and g < 0, then -g - 1 >= 0, and the sum would be >= 0. It is a negative constant.

A certificate of zeros never passes, because the constant 0 is not negative.

### 5.2 R2: use of an equality

`rule R2 I J K BODY`

1. I and J are hyp numbers from 1 to H. With X = hI, the form hI + hJ is identically zero. So X >= 0 and -X >= 0.
2. K is an INT.
3. BODY is a good reference (section 4.1).
4. g - goal(BODY) - K * X is identically zero.
5. Each hyp of BODY is a hyp of this obligation, or the image of a hyp of this obligation under A := L from X (section 4.6).

Why it holds: X = 0, so A and L have the same value, a form and its image have the same value, and K * X = 0.

Reflexivity needs no rule. The names `and_intro` and `implies_intro` in old parts of the log are not rules either.

### 5.3 R12: equality inside the goal

`rule R12 I J K BODY`

Conditions 1, 2, 3 and 5 of R2. In place of condition 4:

4. The image of g under A := L exists: every product that must be written has a `mono` line. And image(g) - goal(BODY) - K * X is identically zero.

The difference to R2: here the goal is replaced too. So `1*mono$1$i$i -9` follows from i = 3 and the BODY goal `0`
with R12, and not with R2.

### 5.4 R3: induction, single form

`rule R3 VAR BASE STEP`, without a `pair` line.

Let a be the factor of VAR in g, 0 when VAR does not occur `[Q19]`.

1. VAR is not a declared name.
2. No hyp of this obligation depends on VAR (section 4.4).
3. No declared name in g depends on VAR. So VAR may occur in g only as a plain term.
4. BASE and STEP are good references.
5. goal(BASE) = g - a * VAR. That is g at VAR = 0.
6. goal(STEP) = g + a. That is g at VAR + 1.
7. Every hyp of BASE is a hyp of this obligation.
8. The hyps of STEP are exactly: every hyp of this obligation, g, and `1*VAR`. None is missing and there is no other.

Claim: for every VAR >= 0, the hyps give g. Only R11 may use this obligation.

### 5.5 R3: induction, pair form

A line `pair PH`, PH a LIN, then `rule R3 VAR B S PB PS`. PH is the partner claim.

F[VAR := T], for T = 0 or T = VAR + 1, replaces VAR in the terms of F, and in the argument of each `app` atom of F. An `app` atom whose argument changes is replaced
by the declared `app` atom of the same function at the new argument.

1. VAR is not a declared name.
2. No hyp of this obligation depends on VAR.
3. g and PH do not depend on VAR through a `mono`, a `cell` or a `rapp`. An `app` with VAR in its argument is allowed.
4. An `app` atom to be replaced whose argument itself contains an `app` atom is refused.
5. Every new `app` atom that is needed has an `app` line. Otherwise refused.
6. B, S, PB and PS are good references.
7. goal(B) = g[VAR := 0] and goal(PB) = PH[VAR := 0].
8. goal(S) = g[VAR := VAR + 1] and goal(PS) = PH[VAR := VAR + 1].
9. Every hyp of B and of PB is a hyp of this obligation.
10. The hyps of S, and also those of PS, are exactly: every hyp of this obligation, g, PH, and `1*VAR`.

Claim: for every VAR >= 0, the hyps give g. The partner is proved too, but R11 reads only the goal. To use the partner, the file states it as the goal of another
obligation.

A `pair` line with the short rule line (`rule R3 VAR B S`), or the long rule line without a `pair` line, is not accepted.

### 5.6 R4: a claim for all values below a bound

`rule R4 VAR HI BODY`, HI a LIN.

1. VAR is not a declared name.
2. No hyp of this obligation depends on VAR, and HI does not depend on VAR. This includes an `app` atom with VAR in its argument (K-4, D-P74).
3. g does not depend on VAR through a `mono`, a `cell` or a `rapp`. An `app` with VAR in its argument is allowed in g: the table `fib_bound` (D-P40) is of
   this kind `[Q20]`.
4. BODY is a good reference.
5. goal(BODY) = g.
6. The hyps of BODY are exactly: every hyp of this obligation, `1*VAR`, and HI - 1 - VAR in canonical form.

Claim: for every VAR with 0 <= VAR < HI, the hyps give g. Only R11 may use this obligation.

### 5.7 R5: two cases

`rule R5 LIN B1 B2`

1. LIN is canonical.
2. B1 and B2 are good references.
3. goal(B1) = g and goal(B2) = g.
4. Each hyp of B1 is a hyp of this obligation, or equals LIN, or has the tag `cell`.
5. Each hyp of B2 is a hyp of this obligation, or equals -LIN - 1, or has the tag `cell`.

Why it holds: for an integer, LIN >= 0 or -LIN - 1 >= 0. A hyp of a child with the tag `cell` was checked in the child by section 6, with its case fact among the
hyps of the child.

### 5.8 R9: spec functions

R9 is R1 with more facts. The checker computes the facts from the `spec` line; the file gives only the numbers. There are three forms. The README gives the syntax of the
first one. The syntax of the other two, and how a reader tells the forms apart, are not documented `[Q21]`.

The certificate condition of all three forms: with t1 ... tH the tightened hyps, e1 ... em the derived facts, and u the tightened form of -g - 1, the numbers
C1 ... CK are NATs, K = H + m + 1, and the sum

C1*t1 + ... + CH*tH + C(H+1)*e1 + ... + C(H+m)*em + CK*u

has no name and a negative constant. Whether the derived facts are tightened is not documented, and it makes no difference: each has a name with the factor 1 or -1.

#### 5.8.1 Base form

`rule R9 A C1 ... CK`

1. A is an `app` atom that occurs in g.
2. Take the terms of g in their order. For each term that is an `app` atom N = F(c) with a constant argument c, let V be the value F(c) (section 4.7). It gives two
   derived facts, in this order: N - V and V - N.
3. Other names may occur in g. They give no facts, and they must cancel in the sum like every name.
4. K = H + 2k + 1, k the number of terms with derived facts.

Not documented: an `app` atom in g whose argument is not constant. By 3 it would be an ordinary name `[Q21]`.

#### 5.8.2 Same function at equal arguments

What is documented (D-M28, D-P38):

1. Two `app` atoms N1 = F(P) and N2 = F(Q) of the same function.
2. With X = P - Q, the forms X and -X are both hyps of this obligation.
3. Derived facts: N1 - N2 and N2 - N1. So K = H + 3.
4. When Q is a constant c, there may be two more facts from V = F(c): N2 - V and V - N2. Then K = H + 5. The log writes "(B - V >= 0, and V - B >= 0)", so this is
   the order of the two.

Not documented: how the line names N1 and N2; the order of the two derived facts of point 3; whether X is P - Q or Q - P (it does not matter if both hyps are asked for);
and whether two equal arguments P = Q need the hyp `0` `[Q21]`.

#### 5.8.3 The recurrence

What is documented (D-M28):

1. Three `app` atoms of one function F, with the arguments L + 2, L + 1 and L: N2, N1 and N0.
2. L is a hyp of this obligation. So L >= 0.
3. Derived facts: with E = N2 - C1 * N1 - C2 * N0 - C0, the two forms E and -E. So K = H + 3.

Not documented: how the line names the atoms or L; the order of E and -E; whether N0 must be declared when C2 = 0, and N1 when C1 = 0 `[Q21]`.

### 5.9 R11: use of a claim for all values

`rule R11 VAR BODY W`, W a LIN.

1. BODY is earlier, accepted, and has rule R3 (either form) or R4. VAR is the VAR of that rule.
2. VAR does not occur in W.
3. The form W is a hyp of this obligation. So W >= 0.
4. When BODY has rule R4 with the bound HI: the form HI - 1 - W is a hyp of this obligation. So W < HI.
5. Every hyp of BODY is a hyp of this obligation.
6. g = goal(BODY)[VAR := W]: VAR is replaced by W in the terms, and in the arguments of the `app` atoms, as in section 5.5. A new `app` atom that is not declared
   refuses the obligation.
7. goal(BODY) does not depend on VAR through a `mono`, a `cell` or a `rapp`. This already follows from the conditions of R3 and R4.

The README also refuses "W already in the goal", from the time when W was one name and terms were not added up. Whether this is still refused after D-P36 is not
documented. Proposal: terms are added up and nothing more is refused `[Q22]`.

### 5.10 R13: a square

`rule R13 K L`, L a LIN.

1. K >= 0.
2. L * L can be written with the declared products (section 4.5).
3. g - L * L - K is identically zero.

The hyps are not used. The check of section 6 still applies to a hyp with the tag `cell`.

### 5.11 R14: a region before and after a store

`rule R14 CASE DIR OLD NEW`

1. OLD and NEW are `cell` atoms of the same region REG with the same index form K.
2. There is a line `store REG V W S VAL` such that OLD has version V and NEW has version W.
3. The case fact (below) holds.
4. The goal is identically:

| CASE | DIR 0 | DIR 1 |
|---|---|---|
| 0 or 1 | NEW - OLD | OLD - NEW |
| 2 | NEW - VAL | VAL - NEW |

Case facts:

| CASE | Meaning | Hyps that must be there |
|---|---|---|
| 0 | K < S | S - K - 1 |
| 1 | K > S | K - S - 1 |
| 2 | K = S | K - S and S - K |

- The case facts are compared in canonical form. When K is the name S, the two hyps of CASE 2 are both the form `0`, and a line `hyp TAG 0` must be there.
- When both S and K are constants, no hyp is needed. The numbers decide: the obligation is refused when the CASE is wrong for them.
- When S is a constant and K is not, or the other way round, the hyps of the table are needed. For a constant S the sources are not clear; see `[Q23]`.
- CASE 0 or 1 with K = S needs a hyp that is a negative constant. Then the hyps contradict each other and accepting is harmless.

### 5.12 R15: a sum over a region

`rule R15 DIR APP`

1. APP is a `rapp` atom, with region REG, version VER and number of elements n.
2. For each j from 0 to n - 1 there is a `cell` atom Rj with region REG, version VER and the constant index j. The rule line does not name them. A missing one
   refuses the obligation.
3. The goal is identically APP - (R0 + ... + R(n-1)) for DIR 0, and the negative of that for DIR 1.

No hyp is used. A cell with an index that is not constant is never used here. When two cells have the same region, version and index, see `[Q11]`.

### 5.13 R16: the product of two hyps

`rule R16 I J C1 ... CK`

1. I and J are hyp numbers from 1 to H. I = J is not mentioned; proposal: allowed `[Q24]`.
2. K = H + 2.
3. P = hI * hJ can be written with the declared products (section 4.5). The hyps are multiplied as written, without tightening.
4. With the tightened hyps t1 ... tH and u the tightened form of -g - 1, the sum C1*t1 + ... + CH*tH + C(H+1)*u + CK*P has no name and a negative constant.
   P is not tightened.

I and J may not point at the goal. A checker that forgets the upper limit H for them accepts a proof that uses its own goal.

The README says "with the product as a last atom". So the number of the negated goal is the last but one.

## 6. The check of hyps with the tag `cell`

This check runs for every obligation, whatever its rule. Each hyp h of obligation N with the tag `cell` needs an earlier obligation M < N such that:

1. M was accepted, and its rule is R14 or R15.
2. The goal of M equals h.
3. When M has rule R14: the case fact of M (one hyp for CASE 0 and 1, both for CASE 2) is a hyp of obligation N.
4. When M has rule R14 and both the store index and the read index are constants: nothing more is needed `[Q23]`.
5. When M has rule R15: nothing more is needed.

When several earlier obligations have the goal h, one that satisfies all points is enough `[Q25]`.

Only the case fact is asked for, not the other hyps of M, because the truth of the goal of an R14 depends only on the declarations and on the case.

Why point 3 matters: with i = j a write changes `bal[i]`. An obligation that uses "bal[i] is unchanged", proved elsewhere under i < j, would prove a false claim (D-P51).

## 7. What an accepted file means

For every choice of integers for the names without a declaration, with the declared names valued as in section 3:

- for an obligation with a rule other than R3 and R4: if every hyp is >= 0, the goal is >= 0;
- for an obligation with rule R3: the same, when also VAR >= 0;
- for an obligation with rule R4: the same, when also 0 <= VAR < HI.

It does not mean that the file describes the program. The following is taken on trust (D-P98):

- that `src` is the recurrence of the program;
- that the `cell`, `store` and `rapp` lines are the reads, writes and sums of the program, none missing, in the right order;
- that every hyp with a tag other than `cell` is true where the generator says it is;
- that each index, call, return and loop of the program has its obligation, with the right goal.

## 8. Text that is not part of the format

- `use NAME` in a Rux program and `@NAME` in a rule line are read by `selfhost/proof/merge_use.sh`. Its output is an ordinary `.oblig` file. The kernel never sees
  `@NAME`, so in an input of the checker it is malformed.
- `assume` and `proved` are output only.
- The names that the generator chooses (`i#3`, `$1`) have no meaning. The only names with a fixed form are those of `mono` lines.

## 9. Limits

| Limit | Value | Source |
|---|---|---|
| size of the file | 4 MiB (4194304 bytes) | README |
| absolute value of every integer | 2^24 = 16777216 | README |
| terms of a linear form | 15 `[Q6]` | README, D-P82 |
| hyps of an obligation | 64 | README |
| obligations | 4096 | README |
| certificate numbers of one R1 | 65 | from the above |
| certificate numbers of one R16 | 66 | from the above |
| certificate numbers of one R9 | not clear, see below `[Q26]` | D-P82 |
| certificate numbers of the whole file | 270336 = 4096 * 66 | README, `MAXCOEF` |
| linear forms of all obligations | 270336 = 4096 * 66 | README, `MAXLIN` |
| terms of the whole file | 1048576 = 2^20 | README, `MAXTERM` |
| different names | 2^20, plus one for each obligation | README, `MAXNAME` |
| elements of a `rapp` | 16 | D-P49 |
| argument of a spec function that is computed | 1024 `[Q18]` | D-P37 |
| value of a spec function that is computed | 2^24 | D-P37 |
| partial product in section 4.5 | 2^28 `[Q15]` | D-P78c |
| different names in one sum | 2048 `[Q26]` | D-P82 |
| number of `spec`, `src`, `app`, `mono`, `cell`, `store`, `rapp` lines | not documented `[Q27]` | |
| length of a name | not documented `[Q27]` | |

Remarks:

- The limits of terms and names follow from the file size, says the README, so a file of at most 4 MiB cannot pass them.
- R9: the log says "up to 69 forms". This is 64 hyps, 4 derived facts and the goal, the second form with a constant. But the base form has two derived facts for each
  app term, and with 15 terms that would be 64 + 30 + 1 = 95.
- 2048 names: R1 can meet at most 65 * 15 = 975 names, and R16 at most 975 + 225 = 1200. An image in R2 or R12 has a few hundred, if products inside products stay as they
  are `[Q16]`. So no valid file is known that passes this limit. The log says that the kernel would stop with trap 71.
- The limits on file text apply to numbers in the file. Whether a computed form that is only compared (HI - 1 - VAR, -LIN - 1) can pass a limit is not a question: a form
  that passes one cannot be equal to a form in the file.
- The generator has its own smaller limits (13 or 24 selected facts, 64 cells, 48 region sums). They are not limits of the format.

## 10. Examples

Each example is complete, except that the `at`, `what`, `note` and `help` texts are short. The expected verdict is accepted.

### 10.1 R1

From i >= 0, i <= n - 1 and n <= 8 follows i <= 7.

```
obligation 1
at a
what w
note n
help h
hyp guard 1*i
hyp guard -1*i 1*n -1
hyp req -1*n 8
goal -1*i 7
rule R1 0 1 1 1
```

The negated goal is i - 8. The sum is (-i + n - 1) + (-n + 8) + (i - 8) = -1. Output: `assume req -1*n 8`, then `proved 1`.

### 10.2 R1 with tightening

From 2x - 1 >= 0 follows x - 1 >= 0. The hyp becomes x - 1, the negated goal is -x.

```
obligation 1
at a
what w
note n
help h
hyp guard 2*x -1
goal 1*x -1
rule R1 1 1
```

### 10.3 R3

For every k >= 0: k + 1 >= 0.

```
obligation 1
at a
what w
note n
help h
goal 1
rule R1 1
obligation 2
at a
what w
note n
help h
hyp guard 1*k 1
hyp guard 1*k
goal 1*k 2
rule R1 1 0 1
obligation 3
at a
what w
note n
help h
goal 1*k 1
rule R3 k 1 2
```

### 10.4 R4 and R11

For every v with 0 <= v < 3: 5 - v >= 0. Then the same for n with 0 <= n <= 2.

```
obligation 1
at a
what w
note n
help h
hyp guard 1*v
hyp guard -1*v 2
goal -1*v 5
rule R1 0 1 1
obligation 2
at a
what w
note n
help h
goal -1*v 5
rule R4 v 3 1
obligation 3
at a
what w
note n
help h
hyp guard 1*n
hyp guard -1*n 2
goal -1*n 5
rule R11 v 2 1*n
```

### 10.5 R5

From y >= x and y >= -x follows y >= 0, by the cases x >= 0 and x <= -1.

```
obligation 1
at a
what w
note n
help h
hyp guard -1*x 1*y
hyp guard 1*x 1*y
hyp guard 1*x
goal 1*y
rule R1 1 0 1 1
obligation 2
at a
what w
note n
help h
hyp guard -1*x 1*y
hyp guard 1*x 1*y
hyp guard -1*x -1
goal 1*y
rule R1 0 1 1 1
obligation 3
at a
what w
note n
help h
hyp guard -1*x 1*y
hyp guard 1*x 1*y
goal 1*y
rule R5 1*x 1 2
```

### 10.6 R12

From i = 3 follows i * i - 9 >= 0. A is i and L is 3. The image of the goal is 9 - 9 = 0.

```
mono mono$1$i$i i i
obligation 1
at a
what w
note n
help h
goal 0
rule R1 1
obligation 2
at a
what w
note n
help h
hyp guard 1*i -3
hyp guard -1*i 3
goal 1*mono$1$i$i -9
rule R12 1 2 0 1
```

### 10.7 R13

(a - b) * (a - b) >= 0.

```
mono mono$1$a$a a a
mono mono$1$a$b a b
mono mono$1$b$b b b
obligation 1
at a
what w
note n
help h
goal 1*mono$1$a$a -2*mono$1$a$b 1*mono$1$b$b
rule R13 0 1*a -1*b
```

### 10.8 R16

From i >= 0 and j >= 0 follows i * j >= 0.

```
mono mono$1$i$j i j
obligation 1
at a
what w
note n
help h
hyp guard 1*i
hyp guard 1*j
goal 1*mono$1$i$j
rule R16 1 2 0 0 1 1
```

### 10.9 R14 and a hyp with the tag `cell`

A store at index s leaves the element at index i unchanged when i < s. The second obligation uses this and lists the case fact.

```
cell a0 bal 0 1*i
cell a1 bal 1 1*i
store bal 0 1 s 5
obligation 1
at a
what w
note n
help h
hyp guard -1*i 1*s -1
goal -1*a0 1*a1
rule R14 0 0 a0 a1
obligation 2
at a
what w
note n
help h
hyp guard -1*i 1*s -1
hyp req 1*a0
hyp cell -1*a0 1*a1
goal 1*a1
rule R1 0 1 1 1
```

Without the first hyp line of obligation 2, and with `rule R1 1 1 1`, it must be refused.

### 10.10 Rules without an example

R2, the pair form of R3, R9 and R15. R9 and `rapp` wait for `[Q21]` and `[Q8]`. An example of the other two can be added when the acceptance test of section 12 needs one.

## 11. Open questions

The answers go into this document as decisions, not as copies of the kernel text.

### 11.1 Questions that stop a second checker

- Q21. Rule R9. What is the exact line of each of the three forms? How does a reader tell them apart? In the second and the third form: which atoms does the line name, in
  which order do the two derived facts stand, and must an atom be declared when its factor C1 or C2 is 0? In the base form: may the goal contain an `app` atom whose
  argument is not constant?
- Q8. Where do the `rapp` lines stand among the declarations?
- Q7. What is the exact syntax of `src`, and does each `src` line follow its `spec` line, or do all `src` lines follow all `spec` lines?
- Q12. In `store REG V W 0 LIN`: is the 0 the index 0, so that any constant index may stand there, or is it a mark? If it is a mark, where is the index? May a
  constant index be negative?

### 11.2 A question about soundness

- Q23. The README says that a cell hyp needs no case fact "for a constant store index". Rule R14 decides the case by the numbers only when the read index is constant too.
  What happens when the store index is constant and the read index is a name? Take a store at index 0 and a cell at index i. An R14 with CASE 1 needs the hyp
  i - 1 >= 0. If the use of its goal then needs no case fact, an obligation without i >= 1 could claim that element i is unchanged, and this is false for i = 0.
  This document asks for the case fact unless both are constants. If the kernel does what the README says, the comparison of P2 will not show it on correct files; a
  mutant is needed.

### 11.3 Questions that can change a verdict

- Q1. Is it right that the later decision wins in the four places of section 0.3? Then the README needs an update.
- Q2. What does the kernel print, and with which exit code does it end, for each limit of section 9? Two texts are known, `number out of range` and "more than 4096
  obligations", and one case ends with trap 71.
- Q3. Is the split of section 1.4 between malformed and refused right? In particular: a wrong number of certificate numbers, an unequal `spec` and `src`, W other than V + 1,
  a second declaration of a name, a circle, a CASE or DIR out of range, a negative K in R13, a reference to a later obligation. And is the whole file read before the
  first obligation is checked?
- Q6. Does the constant count as one of the 15 terms?
- Q9. Is an empty file accepted with `proved 0`? Is a file with declarations only?
- Q10. Must a spec function be declared before an `app` line uses it? Are function names, region names and other names separate, so that a function and a region may have the
  same name?
- Q11. May two names have the same meaning: two `cell` lines with the same region, version and index; two `app` lines with the same function and argument; `mono` lines for
  (a, b) and (b, a)? If yes, which one do the product, R3, R11 and R15 take? The goal is compared by name, so the choice can change the verdict.
- Q13. For the circle test: does a cell depend only on the stores in the history of its version, as in section 3.7? For the dependence on VAR: on all stores of its region, as in
  section 4.4, or only on that history?
- Q14. Are tags ignored when hyps are compared? Example: a child has `hyp guard 1*x` and the parent has `hyp req 1*x`.
- Q15. Which product must stay within 2^28: the product of two factors before the third is multiplied, or each result? Does the bound apply to R13 and R16 in the same way? Is
  2^28 itself allowed?
- Q16. A product whose first name is again a product that contains A: is the inner product replaced too, or does it stay?
- Q17. Is an R2 refused when no name of X has the factor 1, although every hyp of BODY is already a hyp of this obligation? And when X is `0`?
- Q18. Is F(1024) computed? Does the limit 2^24 apply to every value on the way, or also to C1 * f(n-1) and the partial sums?
- Q19. May R3 be used when VAR does not occur in the goal?
- Q20. Is an `app` atom with VAR in its argument allowed in the goal of R4? The README says it only for the pair form of R3, but the library table `fib_bound` needs it.
- Q22. In R11: may a name of W already occur in the goal of BODY? Is an `app` atom whose argument contains another `app` atom refused, as in the pair form of R3? Is W refused
  when it depends on VAR only through a declared name?
- Q24. May I and J be equal in R16?
- Q25. When several earlier R14 or R15 obligations have the goal of a cell hyp, are all of them tried, or only the first?
- Q26. How many certificate numbers may one R9 have, 69 or more? Can a valid file make a sum with more than 2048 names, and what is the
  verdict then?
- Q27. How many lines of each kind of declaration are allowed, and how long may a name be?

### 11.4 Questions about output and bytes

- Q4. In which order are the `assume` lines printed?
- Q5. Which bytes may the free text contain, may it be empty, and is a missing last newline malformed?

## 12. State of the acceptance test of P0

The test has two parts.

1. Every line kind and every rule that occurs in a `.oblig` file of the repository has a section. Checked only against the sources: all line kinds and rules that they name have
   a section here. Not checked against the `.oblig` files, because the author did not open them.
2. A second reader decides the 27 files of `selfhost/tests/proof/accept` and at least one mutant for each rule by hand, with this document only. Not done. With the document as it
   is, files with the second or third form of R9, with `rapp`, or with a constant store index cannot be decided with certainty (section 11.1).

State of the five gaps that the plan lists:

| Gap | State |
|---|---|
| 1. syntax of `rapp` | written, section 3.6. Its place in the file is open: Q8 |
| 2. R15 | written, section 5.12 |
| 3. three forms of R9 | base form written; for the other two only the meaning: Q21 |
| 4. largest number of declarations | open: Q27 |
| 5. four verdicts | written, section 1. The border between them is a proposal: Q2, Q3 |
