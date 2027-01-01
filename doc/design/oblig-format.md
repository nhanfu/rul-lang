# The `.oblig` format: specification for a second checker

Status: phase P0 of `crosskernel-and-cost.md`, section A.4. First written 2026-12-26 at commit 27662aba of branch `rux-primitives`. The 27 open
questions were decided on 2026-12-26 at commit 739d1f92. Not yet accepted: the acceptance test of P0 (section 12) has not been run.

**This specification is not independent of the kernel.** The first version was written without reading the kernel. The questions were then answered by an author
who read `rux/proof/oblig.rux` and ran the kernel. So a mistake of the kernel can have been copied into a rule here, and agreement between
this text and the kernel proves nothing. The independent check is the disagreement tests of the second checker (phase P2, and the mutants of P3), not this document.

## 0. How to read this document

### 0.1 Sources

| Short name | Source | Used for |
|---|---|---|
| README | `rux/proof/README.md` | everything |
| D-..., K-..., "section N of the log" | `doc/design/rux-proof.md` | everything |
| D-D16 | `doc/design/rux-data-types-plan.md`, section 11 | rule R16 only. The README sends the reader there |
| plan | `doc/design/crosskernel-and-cost.md` | the purpose, the four verdicts |
| kernel | `rux/proof/oblig.rux` at commit 739d1f92, read and run | the decisions of section 11, the limits of section 9, the findings of section 13 |

The kernel that was run was built with `ruxc` from that source. It is the same file, byte for byte, as `rux/build/oblig`.

### 0.2 Marks

- `[Qn]` after a statement: the statement was an open question. It is now a rule. Section 11 gives the decision and the example under the same number.
- `[Fn]`: the kernel did something wrong or surprising here. Section 13 describes it, and says how it was corrected.

### 0.3 Where the README is stale

The README was not updated after some later decisions. The kernel follows the later decision in all four places that the first version of this document listed `[Q1]`:

| Subject | README | Later decision: the rule here, and what the kernel does |
|---|---|---|
| R2 and R12 | the equality is A = B, two names | D-P76: A = L, L any linear form |
| R11 | W is a name; BODY has rule R3; "W already in the goal" is refused | D-P36: W is a linear form; D-P39: BODY may also have rule R4; W may occur in the goal |
| R9 base | the argument is 0 or 1; all terms are app atoms | D-P37: any constant argument; D-P39: other names may occur if they cancel |
| `assume` lines | tags `req` and `inv` | D-P83, and the trust table of the README itself: also `ens` |

Reading the kernel gave more places where the README must be changed. It was not edited:

| Subject | README | Kernel, and the rule here |
|---|---|---|
| goal of R4 | a goal that depends on VAR through a product, a cell or a sum is refused in R3, R4 and R11 | R4 accepts it; only R11 refuses to use it `[Q20]` |
| dependence of a cell | on "a store of its region" | on the stores in the history of its version only `[Q13]` |
| R9 | only the base form | three forms `[Q21]` |
| `rapp`, R15 | no syntax | sections 3.6 and 5.12 |
| "Bounds of the kernel" | no number of declarations, and no limit for the entries of one sum | section 9 |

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
| over a limit | a limit of section 9 is passed | nothing on stdout; `oblig: line L: REASON` on stderr; for the size of the file `oblig: input is larger than 4 MiB` | 1 `[Q2]` |

The Rux kernel does not separate the last three by its exit code. The second checker must separate them in its own output. Exit codes of the kernel that are not about
the file: 2 for a wrong command line, 3 when it cannot read its input or write its output.

### 1.1 Order of the checks

1. Read the whole file. The first malformed line, or the first limit of the text that is passed, gives the verdict and stops the check. No obligation is checked before the
   last line has been read, so a malformed line after a refused obligation gives malformed `[Q3]`.
2. Check the declarations as a set: a name that is declared by two kinds of line, and circles (section 3.7).
3. Check the obligations in file order. A refused obligation does not stop the check: every refused obligation is reported. An obligation that needs a refused one
   is refused too.

`--print` does steps 1 and 2 and then prints. It does not do step 3.

### 1.2 Accepted: the output

- One line `assume TAG LIN` for each distinct hyp with the tag `req`, `inv` or `ens` `[Q1]`. Distinct means: another tag or another linear form.
- Then `proved N`, N the number of obligations.
- The order of the `assume` lines is the order of the first occurrence in the file `[Q4]`.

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

The rule `[Q3]`: a fault that can be seen while reading the text gives malformed. A fault of a rule whose line has the right shape gives refused.

| Malformed | Refused |
|---|---|
| any line that section 2 does not allow; a hyp without a known tag; a LIN that is not canonical | a certificate with the wrong number of numbers, also with none |
| every fault of a declaration: an unequal `src`, a second declaration of a name, W other than V + 1, a function that is not declared, a wrong `mono` name, a circle | an obligation number that is 0, this number or a later one |
| a CASE other than 0, 1, 2; a DIR other than 0, 1 | a hyp number that is 0 or above H |
| a name in R14 that is not a declared cell; a name in R15 that is not a declared `rapp` | a name in R9 that is not a declared `app` atom |
| a negative number of a certificate; a negative obligation number in any rule; a negative I or J in R2 or R12 | a negative K in R13; a negative I or J in R9 or R16 |
| `pair` without R3, or with the wrong count of numbers | a cell that R15 needs and that is not declared |
| | a `mono` or `app` line that a rule needs and that does not exist |
| | a product above the bound of section 4.5 |

A number or a count above its limit is "over a limit" (section 9).

For the comparison of P2: refused, malformed and over a limit are all "not accepted". A difference between "accepted" and any other verdict is always a fault of one
side. A difference among the other three is a fault of this table.

## 2. The text

### 2.1 Lines

- Each line ends with one newline. There are no empty lines, no comments and no spaces at the start of a line.
- Words are separated by exactly one space, and there is no space at the end of a line `[F7]`.
- The text after `at`, `what`, `note` and `help` goes to the end of the line and has no meaning for the check. It may contain any
  spaces.
- The text may be empty, but the space after the word must be there: `what ` is right, `what` alone is malformed `[Q5]`.
- The text may contain any byte except the newline, also a carriage return, a zero byte and bytes above 127. It is copied unchanged `[Q5]`.
- A last line without a newline is malformed. A carriage return before the newline is malformed on every other kind of line `[Q5]`.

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

1. The names are in strictly increasing order of their bytes. So no name occurs twice `[F1]`.
2. No factor is 0. A factor 1 is written: `1*x`, not `x`.
3. The constant is last. It is left out when it is 0.
4. The form without terms and with constant 0 is the single word `0`.
5. At most 15 terms with a name. The constant is not counted, so 15 names and a constant are allowed `[Q6]`. A 16th name is over a limit.

Order of bytes: `#` (35), `$` (36), digits, capital letters, `_` (95), small letters. A name that is the beginning of another comes first.

As a hyp or a goal, LIN means the claim LIN >= 0. An equality is two hyps, X and -X. The equality of two linear forms is the equality of their text.

### 2.4 The order of the lines

```
FILE  = DECL* OBLIGATION*
DECL  = SPEC | SRC | APP | MONO | RAPP | CELL | STORE
```

The order of the declarations, the only conditions `[Q7]` `[Q8]`:

1. All `spec` lines come before the first `src` line and before the first `app` line.
2. The `src` lines have the same functions in the same order as the `spec` lines: src number k belongs to spec number k.
3. When a line of another kind comes (`app`, `mono`, `rapp`, `cell`, `store` or an obligation), every `spec` line so far has its `src` line. A file that ends before
   that is malformed too `[F6]`.
4. No `cell` line comes after a `store` line.
5. No declaration comes after an obligation.

So `mono`, `rapp`, `cell` and `store` lines may stand before the `spec` lines, `app` may stand after `mono` or `store`, and `rapp` may stand anywhere among them.

The canonical order, in which `--print` writes the file, is: `spec`, `src`, `app`, `mono`, `rapp`, `cell`, `store`. Within one kind the order of the file is kept.

An empty file, and a file with declarations only, are accepted with `proved 0` `[Q9]`.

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
  "R1"  (" " NAT)*
| "R2"  " " NAT " " NAT " " INT " " NAT
| "R3"  " " NAME " " NAT " " NAT
| "R3"  " " NAME " " NAT " " NAT " " NAT " " NAT
| "R4"  " " NAME " " LIN " " NAT
| "R5"  " " LIN " " NAT " " NAT
| "R9"  " " NAME (" " NAT)*
| "R9"  " " NAME " " NAME " " INT " " INT (" " NAT)*
| "R9"  " " NAME " " NAME " " NAME (" " NAT)*
| "R11" " " NAME " " NAT " " LIN
| "R12" " " NAT " " NAT " " INT " " NAT
| "R13" " " INT " " LIN
| "R14" " " NAT " " NAT " " NAME " " NAME
| "R15" " " NAT " " NAME
| "R16" " " INT " " INT (" " NAT)*
```

- A certificate without numbers has the right shape. Its count is wrong, so the obligation is refused.
- R9: the number of names after `R9` tells the form: one is the base form, two is equal arguments, three is the recurrence `[Q21]`. A name never begins with a digit or
  `-`, so the first word that does ends the names. A fourth name is malformed.
- Every other rule word is malformed. R6, R7, R8 and R10 are not rules of the format. "R10" in the log is the general substitution inside R2 and R12 (D-P76).
- In R4 and R5 a LIN is followed by numbers, and a LIN can end with a number. Read these lines from the end: the last word (R4) or the last two words (R5) are
  obligation numbers, the rest is the LIN. Example: in `rule R5 1*v 3 4` the LIN is `1*v`; in `rule R5 1*v -18 3 4` it is `1*v -18`.

### 2.7 The printed form

`oblig --print` prints the file in the form above. For a file that is already canonical the output is the input, byte for byte. Canonical
means here also: the declarations are in the canonical order of section 2.4. The second checker needs the same function for the comparison of P1.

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

Syntax: `spec NAME INT INT INT INT INT` and `src NAME INT INT INT INT INT` `[Q7]`.

Conditions:

1. For each spec function there is one `spec` line and one `src` line with the same name and the same five numbers, in the order of section 2.4.
2. A function name is declared once.
3. Function names, region names and the names of integers are three separate groups. One word may be used in all three `[Q10]`.

For a negative argument the function has some value about which no rule says anything. Two equal arguments still give the same value.

### 3.2 `app`

Syntax: `app NAME NAME LIN`. Example: `app fk2 fib 1*k 2` says fk2 = fib(k + 2).

Conditions:

1. The second word is a function declared by an earlier `spec` line `[Q10]`.
2. Section 3.7 holds.

The argument may contain declared names. Some rules refuse that (sections 4.4 and 5.5).

### 3.3 `mono`

Syntax: `mono NAME NAME NAME`.

Conditions:

1. NAME is exactly `mono$LEN$A$B`: the text `mono$`, the number of bytes of A as a NAT, `$`, A, `$`, B. A and B are the second and the third name of the line.
2. Section 3.7 holds.

Example: `mono mono$1$i$size i size`.

LEN is needed because names may contain `$`. A and B may themselves be declared names, for example another product.

The order of A and B is free. A rule that needs the product of x and y takes the first `mono` line in the file with the pair (x, y) or (y, x) `[Q11]`.

A name that looks like `mono$1$a$b` but has no `mono` line is an ordinary name without a meaning.

### 3.4 `cell`

Syntax: `cell NAME NAME NAT LIN`: atom, region, version, index.

Conditions: section 3.7. The index may be a constant or any linear form. The region name needs no declaration of its own.

### 3.5 `store`

Syntax: `store NAME NAT NAT INDEX LIN`: region, version before, version after, index, stored value.

Conditions:

1. W = V + 1.
2. For each pair (REG, V) there is at most one `store` line.
3. INDEX is one NAME or one NAT. A NAT is the constant index itself: `store bal 0 1 3 1*z` writes z to element 3. A negative constant is malformed `[Q12]`.
   An index such as `1*i 1` cannot be written.

A version that no `store` line makes is a state about which nothing is known.

### 3.6 `rapp`

Syntax: `rapp NAME NAME NAT NAT`: atom, region, version, number of elements. Its place in the file: section 2.4 `[Q8]`.

Conditions:

1. The number of elements is a constant from 0 to 16. With 0 the sum is 0. Any other form is malformed.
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

The table follows the history of the state and not "all stores of the region" `[Q13]`: `bal[i] = bal[i] - 1` stores a value that uses a cell of the state before it, and
with all stores of the region that ordinary program would be a circle. The history of (REG, W) is the store that makes W, the store that makes W - 1, and so on, until a
version that no store makes.

A second checker must have this test for a reason that section 6 explains: without it, two hyps with the tag `cell` could support each other.

Example of a circle: `cell n bal 1 1*i` and `store bal 0 1 i 1*n 1`. The store makes the state in which n is read, and stores n + 1.

Two different names with the same meaning are allowed: two `cell` lines with the same region, version and index, two `app` lines with the same function and argument, two
`rapp` lines, or `mono` lines for (a, b) and (b, a). They are different names, and no rule knows that they are equal. Where a rule looks for a declared name by its
meaning (a product in section 4.5, a new `app` atom in R3 and R11, a cell in R15), it takes the first line in the file that fits `[Q11]`.

## 4. Parts that several rules use

### 4.1 Reference to an earlier obligation

A number that names an obligation must satisfy:

1. It is at least 1 and smaller than the number of this obligation.
2. That obligation was accepted.
3. Its rule is not R3 (in either form) and not R4. Exception: BODY of R11, where it must be R3 or R4.

Reason for 3: an accepted obligation normally holds for all values of its names. One with rule R3 or R4 holds only for VAR >= 0, or for 0 <= VAR < HI.

### 4.2 "Is a hyp of"

"Every hyp of X is a hyp of Y" compares linear forms. Order and repetition do not matter. The tag does not matter either `[Q14]`. The two rules that
look at a tag are R5 (section 5.7) and the check of section 6.

### 4.3 Tightening

For a linear form with factors c1 ... ck and constant c:

- d = the greatest common divisor of c1 ... ck; d = 1 when there are no names.
- The result has the factors ci / d and the constant floor(c / d). Floor rounds down, also for negative numbers: floor(-1 / 2) = -1.

It is right because the sum of the terms is a multiple of d. It is used for the certificates of R1, R9 and R16. All other comparisons are exact.

### 4.4 Dependence on a name

A linear form depends on VAR when VAR occurs in it, or when one of its names depends on VAR:

- `app`: its argument depends on VAR.
- `mono`: A or B is VAR or depends on VAR.
- `cell`: its index depends on VAR, or the index or the stored value of a store in the history of its version does.
- `rapp`: the index or the stored value of a store in the history of its version does.

This goes to any depth. A store that comes after the version does not count `[Q13]`: with `cell c reg 0 1*i` and `store reg 0 1 v 1*w`, c does not depend on v.

VAR itself must not be a declared name, in R3, R4 and R11.

### 4.5 The product of two linear forms

P * Q is computed term by term. A product of two names x and y becomes the name of the `mono` line for the pair, in either order. When there is no such line the
rule refuses the obligation, also when the factor of the product would be 0 because a certificate number is 0. A name times a constant and a constant times a constant are ordinary.

The bound `[Q15]`. A product is always added with a scale c. For each factor p of the first form P, the constant of P included, |c * p| <= 2^28 = 268435456 must hold.
2^28 itself is allowed. If it does not hold, the obligation is refused. The factors of Q and the results are not bounded.

| Rule | c | P, the first form |
|---|---|---|
| R16 | the last certificate number | hyp I |
| R2, R12 | the factor of the product name in the form | the image of the first name of the `mono` line |
| R13 | -1 | L. The bound cannot be passed |

So the order counts: with hyp I = -17 and the number 2^24 an R16 is refused, and with I and J exchanged it can be accepted. The second checker needs no such bound for its own
arithmetic, but it needs it for an equal verdict.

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
- every other name stays, also an `app` or a `cell` whose argument or index contains A, and a product of products in which A is only inside the inner product `[Q16]`;
- the constant stays.

The replacement is done once. L is not searched again for A.

When X has no name with the factor 1 there is no image `[Q17]`. R12 is then refused. R2 is still accepted when every hyp of BODY is itself a hyp of this obligation. X may
be the form `0`, and then I and J may be equal.

### 4.7 The value of a spec function at a constant

F(c) for a constant c >= 0 is computed from the `spec` line: V0, V1, then the recurrence. It is refused when c is negative, when c passes 1024, or when a value on the
way is above 2^24 in absolute value. Example: fib(36) = 14930352 is allowed; fib(37) = 24157817 is refused.

c = 1024 is allowed. The limit 2^24 is for the values f(n). The products C1 * f(n-1) and the partial sums are not limited `[Q18]`.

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

Let a be the factor of VAR in g. VAR need not occur in g; then a = 0 `[Q19]`.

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
3. g and PH do not depend on VAR through a `mono`, a `cell` or a `rapp`. An `app` with VAR in its argument is allowed, but the argument must not depend on VAR through a
   declared name.
4. An `app` atom to be replaced whose argument itself contains an `app` atom is refused. A `mono`, `cell` or `rapp` atom that does not depend on VAR is allowed in the
   argument.
5. Every new `app` atom that is needed has an `app` line. Otherwise refused. When there are several, the first is taken `[Q11]`.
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
3. There is no condition on g. An `app`, `mono`, `cell` or `rapp` atom in g may depend on VAR `[Q20]`. The claim below is right in every case, because BODY holds for
   all values of VAR. The place where it matters is R11, which replaces VAR and refuses such a goal (section 5.9).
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

R9 is R1 with more facts. The checker computes the facts from the `spec` line; the file gives only the numbers. The number of names in the rule line tells
which of the three forms it is `[Q21]`:

| Form | Rule line | K |
|---|---|---|
| base | `rule R9 A C1 ... CK` | H + 2k + 1 |
| equal arguments | `rule R9 A B I J C1 ... CK` | H + 3, or H + 5 when the argument of B is a constant |
| recurrence | `rule R9 A B C C1 ... CK` | H + 3 |

The certificate condition of all three forms: with t1 ... tH the tightened hyps, e1 ... em the derived facts in the order given below, and u the tightened form of -g - 1,
the numbers are NATs, K = H + m + 1, and the sum

C1*t1 + ... + CH*tH + C(H+1)*e1 + ... + C(H+m)*em + CK*u

has no name and a negative constant. The derived facts need no tightening: each has a name with the factor 1 or -1, or is `0`.

#### 5.8.1 Base form

`rule R9 A C1 ... CK`

1. A is an `app` atom that occurs in g.
2. Every `app` atom in g has a constant argument. One with another argument refuses the obligation, also when a hyp speaks about it.
3. Take the terms of g in their order. For each term that is an `app` atom N = F(c), let V be the value F(c) (section 4.7). It gives two derived facts, in this order:
   N - V and V - N. When a value cannot be computed, the obligation is refused.
4. Other names may occur in g, also `mono`, `cell` and `rapp` atoms. They give no facts, and they must cancel in the sum like every name.
5. K = H + 2k + 1, k the number of `app` atoms in g.

#### 5.8.2 Same function at equal arguments

`rule R9 A B I J C1 ... CK`

1. A and B are `app` atoms of the same function. P is the argument of A and Q the argument of B. A and B may be the same atom.
2. I and J are hyp numbers from 1 to H. hI is identically P - Q, and hI + hJ is identically zero. The direction counts: with I and J exchanged the obligation is refused.
   When P = Q, a hyp `0` must be there, and I = J may name it.
3. Derived facts: A - B, then B - A. K = H + 3.
4. When Q is a constant c, let V = F(c). There are two more facts after them: B - V, then V - B. K is then H + 5, and H + 3 numbers are refused. When V cannot be
   computed (a negative c, for example), the obligation is refused, also when it would not need V.
5. When only P is a constant there are no additional facts.

#### 5.8.3 The recurrence

`rule R9 A B C C1 ... CK`

1. A, B and C are `app` atoms of one function F. All three must be declared, also when the factor C1 or C2 of the `spec` line is 0.
2. With L the argument of C: the argument of B is identically L + 1, and that of A is identically L + 2.
3. The form L is a hyp of this obligation. So L >= 0. This holds for a constant L too.
4. Derived facts, with c1, c2, c0 the first three numbers of the `spec` line: E = A - c1 * B - c2 * C - c0, then -E. K = H + 3.

### 5.9 R11: use of a claim for all values

`rule R11 VAR BODY W`, W a LIN.

1. BODY is earlier, accepted, and has rule R3 (either form) or R4. VAR is the VAR of that rule.
2. VAR does not occur in W as a term, and W contains no `app` atom and no `mono` atom. A `cell` or `rapp` atom is allowed in W, also one that depends on VAR: W then
   stands for one integer, and BODY holds for every integer in its range `[Q22]`.
3. The form W is a hyp of this obligation. So W >= 0. A constant W needs its line too: `hyp guard 1` for W = 1.
4. When BODY has rule R4 with the bound HI: the form HI - 1 - W is a hyp of this obligation. So W < HI.
5. Every hyp of BODY is a hyp of this obligation.
6. g = goal(BODY)[VAR := W]: VAR is replaced by W in the terms, and in the arguments of the `app` atoms, as in section 5.5. A new `app` atom that is not declared
   refuses the obligation.
7. goal(BODY) does not depend on VAR through a `mono`, a `cell` or a `rapp`, nor through a declared name inside the argument of an `app` atom. For a BODY with rule R4 this
   does not follow from the conditions of R4, so it must be tested here `[Q20]`.
8. An `app` atom of goal(BODY) that has VAR in its argument has no `app` atom and no `mono` atom in that argument. (The pair form of R3 allows a `mono` atom there.)

A name of W may already occur in goal(BODY). The terms are added up: with goal(BODY) = n + v and W = n the goal is `2*n` `[Q22]`.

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
- When S and K are both constants, no hyp is needed. The numbers decide: the obligation is refused when the CASE is wrong for them `[Q23]`.
- When S is a constant and K is not, the obligation is refused, whatever its hyps are `[Q23]`.
- When S is a name and K is a constant, the hyps of the table are needed.
- CASE 0 or 1 with K = S needs a hyp that is a negative constant. Then the hyps contradict each other and accepting is harmless.

### 5.12 R15: a sum over a region

`rule R15 DIR APP`

1. APP is a `rapp` atom, with region REG, version VER and number of elements n.
2. For each j from 0 to n - 1 there is a `cell` atom Rj with region REG, version VER and the constant index j. The rule line does not name them. A missing one
   refuses the obligation. When two cells fit, the first line in the file is Rj `[Q11]`.
3. The goal is identically APP - (R0 + ... + R(n-1)) for DIR 0, and the negative of that for DIR 1.

No hyp is used. A cell with an index that is not constant is never used here.

### 5.13 R16: the product of two hyps

`rule R16 I J C1 ... CK`

1. I and J are hyp numbers from 1 to H. I = J is allowed: the square of one hyp `[Q24]`.
2. K = H + 2.
3. P = hI * hJ can be written with the declared products (section 4.5). The hyps are multiplied as written, without tightening.
4. With the tightened hyps t1 ... tH and u the tightened form of -g - 1, the sum C1*t1 + ... + CH*tH + C(H+1)*u + CK*P has no name and a negative constant.
   P is not tightened.
5. The sum has at most 1024 entries. The number of entries is the number of terms of all hyps and of the goal, plus (a + 1) * (b + 1) - 1, with a and b the numbers of terms
   of hI and hJ. Constants are not counted in a and b. More is over a limit `[Q26]`, `[F2]`. The conditions 1 to 3 are tested first.

I and J may not point at the goal. A checker that forgets the upper limit H for them accepts a proof that uses its own goal.

The README says "with the product as a last atom". So the number of the negated goal is the last but one.

## 6. The check of hyps with the tag `cell`

This check runs for every obligation, whatever its rule. Each hyp h of obligation N with the tag `cell` needs an earlier obligation M < N such that:

1. M was accepted, and its rule is R14 or R15.
2. The goal of M equals h.
3. When M has rule R14: the case fact of M (one hyp for CASE 0 and 1, both for CASE 2) is a hyp of obligation N.
4. When the store index of M is a constant: nothing more is needed. By section 5.11 the read index is then a constant too, so the numbers decided the case `[Q23]`.
5. When M has rule R15: nothing more is needed.

When several earlier obligations have the goal h, all are tried, and one that satisfies all points is enough `[Q25]`.

Only the case fact is asked for, not the other hyps of M, because the truth of the goal of an R14 depends only on the declarations and on the case.

The case fact may be any hyp of N, also one with the tag `cell`, which then needs its own M. This matters in R5, where a child may have cell hyps that the parent does not
list. It is right only because declarations have no circle: the goal of an R14 contains its atom NEW; if that goal is the case fact of another R14 with the atom NEW2,
then NEW occurs in the index of the read or of the store of that one, so NEW2 depends on NEW. A ring of cell hyps that support each other would be a circle of declarations.
So a checker without the test of section 3.7 is wrong here too.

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

- `use NAME` in a Rux program and `@NAME` in a rule line are read by `rux/proof/merge_use.sh`. Its output is an ordinary `.oblig` file. The kernel never sees
  `@NAME`, so in an input of the checker it is malformed.
- `assume` and `proved` are output only.
- The names that the generator chooses (`i#3`, `$1`) have no meaning. The only names with a fixed form are those of `mono` lines.

## 9. Limits

The file is over a limit when one of these is passed. "Message" is the text of the kernel after `oblig: line L: `; the exit code is 1 if nothing else is said `[Q2]`.

| Limit | Value | Message of the kernel |
|---|---|---|
| size of the file | 4194304 bytes | `oblig: input is larger than 4 MiB`, without a line number `[F5]` |
| absolute value of every integer of the file | 2^24 = 16777216 | `number out of range` |
| terms with a name in one LIN | 15 `[Q6]` | `more than 15 terms in one linear form` |
| hyps of an obligation | 64 | `more than 64 hyp lines in one obligation` |
| obligations | 16384 | `more than 16384 obligations` |
| `spec` lines (and as many `src` lines) | 8 `[Q27]` | `more than 8 spec functions` |
| `app` lines | 256 `[Q27]` | `more than 256 apps` |
| `mono` lines | 64 `[Q27]` | `more than 64 monomials` |
| `cell` lines | 256 `[Q27]` | `more than 256 cells` `[F8]` |
| `store` lines | 128 `[Q27]` | `more than 128 stores` `[F8]` |
| `rapp` lines | 128 `[Q27]` | `more than 128 rapps` `[F8]` |
| certificate numbers of the whole file | 1081344 = 16384 * 66 | `more than 1081344 certificate coefficients` |
| entries of the sum of one R16 | 1024 `[Q26]` | `the sum of rule R16 has more than 1024 terms`, with the line of the rule `[F2]` |

These bounds give refused (or malformed for the first one), not "over a limit":

| Bound | Value | When it is passed |
|---|---|---|
| elements of a `rapp` | 16 | malformed |
| argument of a spec function that is computed | 1024, allowed `[Q18]` | refused |
| value of a spec function that is computed | 2^24, allowed | refused |
| scale times a factor of the first form in a product, section 4.5 | 2^28, allowed `[Q15]` | refused |

Remarks:

- A name has no limit of its own. A name of 1000000 bytes was accepted `[Q27]`.
- The number of certificate numbers has no limit for one rule line. The right count is at most 65 for R1, 66 for R16, 69 for the second form of R9, 67 for the third, and 95 for
  the base form (64 hyps, 15 `app` atoms with two facts each, the goal) `[Q26]`. A wrong count is refused.
- The sums of the other rules have at most 975 entries in R1, 1005 in R9 and 660 in R2 and R12, so they cannot pass 1024. This is computed from the other limits. The kernel
  has room for 1024 entries, and not for the 2048 names that the log mentions.
- Linear forms have no limit of their own. The other limits allow at most 270720: 66 for each of 4096 obligations, and 384 in the declarations. The kernel has room for 271360 `[F3]`.
- Terms and names in the file cannot pass the room of the kernel, because of the size of the file. The forms that the kernel computes use the same room, and it is free again after
  each obligation `[F3]`.
- The limits on file text apply to numbers in the file. Whether a computed form that is only compared (HI - 1 - VAR, -LIN - 1) can pass a limit is not a question: a form
  that passes one cannot be equal to a form in the file.
- The generator has its own smaller limits (13 or 24 selected facts, 256 cells, 48 region sums). They are not limits of the format.

## 10. Examples

The form of the examples here and in sections 11 and 13:

- ` ; ` stands for a newline, so one obligation is one line here. In a file these are separate lines.
- The four lines `at`, `what`, `note` and `help` after each `obligation` line are left out. To run an example, put `at a`, `what w`, `note n`, `help h` there.
- The word after the three backticks is the result of the kernel: `accepted` (exit 0), `refused` (exit 1 and a block for an obligation), `malformed` (exit 1 and a line that begins
  with `oblig: line`), `trap` (exit 71 and no text). Where this document asks for another verdict, the text says so.

Every example was run with the kernel.

### 10.1 R1

From i >= 0, i <= n - 1 and n <= 8 follows i <= 7.

```accepted
obligation 1 ; hyp guard 1*i ; hyp guard -1*i 1*n -1 ; hyp req -1*n 8 ; goal -1*i 7 ; rule R1 0 1 1 1
```

The negated goal is i - 8. The sum is (-i + n - 1) + (-n + 8) + (i - 8) = -1. Output: `assume req -1*n 8`, then `proved 1`.

### 10.2 R1 with tightening

From 2x - 1 >= 0 follows x - 1 >= 0. The hyp becomes x - 1, the negated goal is -x.

```accepted
obligation 1 ; hyp guard 2*x -1 ; goal 1*x -1 ; rule R1 1 1
```

### 10.3 R3

For every k >= 0: k + 1 >= 0.

```accepted
obligation 1 ; goal 1 ; rule R1 1
obligation 2 ; hyp guard 1*k 1 ; hyp guard 1*k ; goal 1*k 2 ; rule R1 1 0 1
obligation 3 ; goal 1*k 1 ; rule R3 k 1 2
```

### 10.4 R4 and R11

For every v with 0 <= v < 3: 5 - v >= 0. Then the same for n with 0 <= n <= 2.

```accepted
obligation 1 ; hyp guard 1*v ; hyp guard -1*v 2 ; goal -1*v 5 ; rule R1 0 1 1
obligation 2 ; goal -1*v 5 ; rule R4 v 3 1
obligation 3 ; hyp guard 1*n ; hyp guard -1*n 2 ; goal -1*n 5 ; rule R11 v 2 1*n
```

### 10.5 R5

From y >= x and y >= -x follows y >= 0, by the cases x >= 0 and x <= -1.

```accepted
obligation 1 ; hyp guard -1*x 1*y ; hyp guard 1*x 1*y ; hyp guard 1*x ; goal 1*y ; rule R1 1 0 1 1
obligation 2 ; hyp guard -1*x 1*y ; hyp guard 1*x 1*y ; hyp guard -1*x -1 ; goal 1*y ; rule R1 0 1 1 1
obligation 3 ; hyp guard -1*x 1*y ; hyp guard 1*x 1*y ; goal 1*y ; rule R5 1*x 1 2
```

### 10.6 R12

From i = 3 follows i * i - 9 >= 0. A is i and L is 3. The image of the goal is 9 - 9 = 0.

```accepted
mono mono$1$i$i i i
obligation 1 ; goal 0 ; rule R1 1
obligation 2 ; hyp guard 1*i -3 ; hyp guard -1*i 3 ; goal 1*mono$1$i$i -9 ; rule R12 1 2 0 1
```

### 10.7 R13

(a - b) * (a - b) >= 0.

```accepted
mono mono$1$a$a a a ; mono mono$1$a$b a b ; mono mono$1$b$b b b
obligation 1 ; goal 1*mono$1$a$a -2*mono$1$a$b 1*mono$1$b$b ; rule R13 0 1*a -1*b
```

### 10.8 R16

From i >= 0 and j >= 0 follows i * j >= 0.

```accepted
mono mono$1$i$j i j
obligation 1 ; hyp guard 1*i ; hyp guard 1*j ; goal 1*mono$1$i$j ; rule R16 1 2 0 0 1 1
```

### 10.9 R14 and a hyp with the tag `cell`

A store at index s leaves the element at index i unchanged when i < s. The second obligation uses this and lists the case fact.

```accepted
cell a0 bal 0 1*i ; cell a1 bal 1 1*i ; store bal 0 1 s 5
obligation 1 ; hyp guard -1*i 1*s -1 ; goal -1*a0 1*a1 ; rule R14 0 0 a0 a1
obligation 2 ; hyp guard -1*i 1*s -1 ; hyp req 1*a0 ; hyp cell -1*a0 1*a1 ; goal 1*a1 ; rule R1 0 1 1 1
```

Without the first hyp line of obligation 2, and with `rule R1 1 1 1`, it must be refused.

### 10.10 R9, base form

F(2) = 2 * 7 + 1 = 15 for the function with F(0) = 3 and F(1) = 7. From w >= 0 follows F(2) + w >= 15.

```accepted
spec f 2 0 1 3 7 ; src f 2 0 1 3 7 ; app c f 2
obligation 1 ; hyp guard 1*w ; goal 1*c 1*w -15 ; rule R9 c 1 1 0 1
```

### 10.11 R9, equal arguments

From i = 1 follows F(i) = 7. B has a constant argument, so there are H + 5 = 7 numbers.

```accepted
spec f 2 0 1 3 7 ; src f 2 0 1 3 7 ; app p f 1*i ; app q f 1
obligation 1 ; hyp guard 1*i -1 ; hyp guard -1*i 1 ; goal 1*p -7 ; rule R9 p q 1 2 0 0 1 0 1 0 1
```

### 10.12 R9, recurrence

F(k + 2) = 2 * F(k + 1) + 1 for k >= 0. The atom z is needed although its factor is 0.

```accepted
spec f 2 0 1 3 7 ; src f 2 0 1 3 7 ; app x f 1*k 2 ; app y f 1*k 1 ; app z f 1*k
obligation 1 ; hyp inv 1*k ; goal 1*x -2*y -1 ; rule R9 x y z 0 1 0 1
```

### 10.13 R15

```accepted
rapp s reg 0 2 ; cell a reg 0 0 ; cell b reg 0 1
obligation 1 ; goal -1*a -1*b 1*s ; rule R15 0 s
```

R2 has examples in section 11 (Q14, Q17). The pair form of R3 has none here; `rux/tests/proof/accept/inst_fib_mono.oblig` has one.

## 11. The decided questions

All 27 questions are decided. Each decision says where the rule stands. The user delegated the decisions; none of them was confirmed by the user one by one.

How the answers were found: the kernel source was read, and every example below was run with the kernel. Section 10 explains the form of the examples.

### 11.1 Questions that stopped a second checker

#### Q21. The three forms of R9

Decision: section 5.8. The number of names tells the form. Examples of all three that are accepted: sections 10.10 to 10.12.

The base form with an `app` atom in the goal whose argument is not constant:
```refused
spec f 2 0 1 3 7 ; src f 2 0 1 3 7 ; app c f 1 ; app p f 1*i
obligation 1 ; hyp guard 1*p ; goal 1*c 1*p -7 ; rule R9 c 1 1 0 1
```

The hyps in the other direction (I and J exchanged):
```refused
spec f 2 0 1 3 7 ; src f 2 0 1 3 7 ; app p f 1*i ; app q f 1*j
obligation 1 ; hyp guard 1*i -1*j ; hyp guard -1*i 1*j ; goal 1*p -1*q ; rule R9 p q 2 1 0 0 1 0 1
```

The recurrence with the third atom not declared, although its factor is 0:
```refused
spec f 2 0 1 3 7 ; src f 2 0 1 3 7 ; app x f 1*k 2 ; app y f 1*k 1
obligation 1 ; hyp inv 1*k ; goal 1*x -2*y -1 ; rule R9 x y z 0 1 0 1
```

#### Q8. The place of the `rapp` lines

Decision: anywhere before the first obligation, but not between a `spec` line and its `src` line. The canonical place is after `mono` and before `cell`. Section 2.4.

A `rapp` line after the `store` line:
```accepted
cell c reg 0 1*i ; store reg 0 1 i 5 ; rapp r reg 0 0
obligation 1 ; goal 0 ; rule R1 1
```

#### Q7. The syntax and the place of `src`

Decision: the same words as `spec`. First all `spec` lines, then all `src` lines, in the same order. Section 2.4.

Two functions:
```accepted
spec f 1 1 0 0 1 ; spec g 2 0 0 1 1 ; src f 1 1 0 0 1 ; src g 2 0 0 1 1
obligation 1 ; goal 0 ; rule R1 1
```

Each `src` after its own `spec`:
```malformed
spec f 1 1 0 0 1 ; src f 1 1 0 0 1 ; spec g 2 0 0 1 1 ; src g 2 0 0 1 1
obligation 1 ; goal 0 ; rule R1 1
```

#### Q12. The constant index of a `store`

Decision: the number is the index itself. Any NAT may stand there; a negative one is malformed. Section 3.5.

A write of z to element 3:
```accepted
cell o reg 0 3 ; cell n reg 1 3 ; store reg 0 1 3 1*z
obligation 1 ; goal 1*n -1*z ; rule R14 2 0 o n
```

The same with the index -1:
```malformed
cell o reg 0 3 ; cell n reg 1 3 ; store reg 0 1 -1 1*z
obligation 1 ; goal 0 ; rule R1 1
```

### 11.2 The question about soundness

#### Q23. A constant store index and a read index that is a name

Decision: an R14 is refused when the store index is a constant and the read index is not. Sections 5.11 and 6.

The kernel has no fault here. The feared case was: an R14 is accepted because of the hyp i - 1 >= 0, and its goal is then used without that hyp. The first half never
happens. The README sentence is right: a use needs no case fact for a constant store index, because the read index is then a constant too. A store at a constant index
tells nothing about a read at a named index in this format. This refuses some true claims, and accepts no false one.

The R14, although its hyp says i >= 1:
```refused
cell o reg 0 1*i ; cell n reg 1 1*i ; store reg 0 1 0 7
obligation 1 ; hyp guard 1*i -1 ; goal 1*n -1*o ; rule R14 1 0 o n
```

The other way round, the store index is a name and the read index is 3. The R14 (obligation 1) is accepted, but the use without the case fact (obligation 2) is refused:
```refused
cell o reg 0 3 ; cell n reg 1 3 ; store reg 0 1 s 7
obligation 1 ; hyp guard 1*s -4 ; goal 1*n -1*o ; rule R14 0 0 o n
obligation 2 ; hyp cell 1*n -1*o ; goal 1*n -1*o ; rule R1 1 1
```

The same use with the case fact:
```accepted
cell o reg 0 3 ; cell n reg 1 3 ; store reg 0 1 s 7
obligation 1 ; hyp guard 1*s -4 ; goal 1*n -1*o ; rule R14 0 0 o n
obligation 2 ; hyp guard 1*s -4 ; hyp cell 1*n -1*o ; goal 1*n -1*o ; rule R1 0 1 1
```

### 11.3 Questions that can change a verdict

#### Q1. Which source wins

Decision: the later decision, in all four places. Section 0.3 lists them, and more places where the README is stale. The README was not edited.

R11 with W a linear form and BODY of rule R4, both against the README:
```accepted
obligation 1 ; hyp guard 1*v ; hyp guard -1*v 9 ; goal 1*v ; rule R1 1 0 1
obligation 2 ; goal 1*v ; rule R4 v 10 1
obligation 3 ; hyp guard 1*n 2 ; hyp guard -1*n 7 ; goal 1*n 2 ; rule R11 v 2 1*n 2
```

#### Q2. What the kernel does at each limit

Decision: the table of section 9. All limits of the text give exit 1. With the old kernel three cases gave no text: 71 for a sum that is too long or a full room for forms, 74 for a file above 8 MiB (F2, F3, F5).

Each limit with a number in the first table was run at the limit and one above it. For example, 4096 obligations: `proved 4096`; 4097 obligations: exit 1 with
`oblig: line 28673: more than 4096 obligations`.

#### Q3. Malformed or refused

Decision: the two columns of section 1.4. The proposal of the first version was right except in two places: a name in R14 or R15 that is not declared is malformed, and a
negative I or J in R9 or R16 is refused. The whole file is read first.

A refused obligation, and then a malformed line:
```malformed
obligation 1 ; goal -1 ; rule R1 1
obligation 2 ; goal 0 ; rule R1 x
```

A negative K in R13:
```refused
obligation 1 ; goal -1 ; rule R13 -1 0
```

#### Q6. The constant and the 15 terms

Decision: the constant is not counted. Section 2.3.

15 names and a constant:
```accepted
obligation 1 ; hyp req 1*a 1*b 1*c 1*d 1*e 1*f 1*g 1*h 1*i 1*j 1*k 1*l 1*m 1*n 1*o 1 ; goal 1*a 1*b 1*c 1*d 1*e 1*f 1*g 1*h 1*i 1*j 1*k 1*l 1*m 1*n 1*o 1 ; rule R1 1 1
```

#### Q9. An empty file

Decision: accepted, `proved 0`. The same for a file with declarations only. Section 2.4. A file with one newline and nothing else is malformed.

Declarations only:
```accepted
mono mono$1$a$b a b
```

#### Q10. Order and groups of names

Decision: the function must be declared before the `app` line. Functions, regions and integers are separate groups. Section 3.1.

One word for a function, a region, and an atom:
```accepted
spec a 1 1 0 0 1 ; src a 1 1 0 0 1 ; app a a 0 ; cell c a 0 1*i
obligation 1 ; goal 1*a ; rule R9 a 1 0 1
```

#### Q11. Two names with one meaning

Decision: allowed. A rule that looks for a name by its meaning takes the first line of the file. Section 3.7. So the order of the declarations can change the verdict.

The product of a and b is the name of the first line:
```accepted
mono mono$1$a$b a b ; mono mono$1$b$a b a
obligation 1 ; hyp guard 1*a ; hyp guard 1*b ; goal 1*mono$1$a$b ; rule R16 1 2 0 0 1 1
```

The same with the two lines exchanged:
```refused
mono mono$1$b$a b a ; mono mono$1$a$b a b
obligation 1 ; hyp guard 1*a ; hyp guard 1*b ; goal 1*mono$1$a$b ; rule R16 1 2 0 0 1 1
```

#### Q13. Which stores a cell depends on

Decision: those in the history of its version, for the circle test and also for the dependence on VAR. Sections 3.7 and 4.4. This is sound: a later store does not change an earlier state.

The stored value uses a cell of the state before the store:
```accepted
cell n bal 0 1*i ; store bal 0 1 i 1*n 1
obligation 1 ; goal 0 ; rule R1 1
```

The same cell in the state after the store:
```malformed
cell n bal 1 1*i ; store bal 0 1 i 1*n 1
obligation 1 ; goal 0 ; rule R1 1
```

R3 with VAR = v, and a hyp about a cell of state 0. The store to state 1 uses v. With the cell in state 1 the last obligation is refused:
```accepted
cell c reg 0 1*i ; store reg 0 1 v 1*w
obligation 1 ; hyp req 1*c ; goal 1 ; rule R1 0 1
obligation 2 ; hyp req 1*c ; hyp guard 1*v 1 ; hyp guard 1*v ; goal 1*v 2 ; rule R1 0 1 0 1
obligation 3 ; hyp req 1*c ; goal 1*v 1 ; rule R3 v 1 2
```

#### Q14. Tags in comparisons

Decision: ignored. Section 4.2.

BODY has the tag `guard`, this obligation has `req`:
```accepted
obligation 1 ; hyp guard 1*x ; goal 1*x ; rule R1 1 1
obligation 2 ; hyp req 1*x ; hyp ssa 0 ; goal 1*x ; rule R2 2 2 0 1
```

#### Q15. The bound 2^28

Decision: it is for the scale times each factor of the first form, inclusive. Section 4.5. It can refuse a true claim; it cannot accept a false one.

16 * 2^24 = 2^28:
```accepted
obligation 1 ; hyp guard -16 ; hyp guard 1 ; goal 5 ; rule R16 1 2 0 0 0 16777216
```

17 * 2^24 is above it:
```refused
obligation 1 ; hyp guard -17 ; hyp guard 1 ; goal 5 ; rule R16 1 2 0 0 0 16777216
```

The same with I and J exchanged:
```accepted
obligation 1 ; hyp guard -17 ; hyp guard 1 ; goal 5 ; rule R16 2 1 0 0 0 16777216
```

#### Q16. A product of products

Decision: the inner product stays as it is. Section 4.6.

The equality is i = j. The name of (i * j) * k is unchanged in the image:
```accepted
mono mono$1$i$j i j ; mono mono$10$mono$1$i$j$k mono$1$i$j k
obligation 1 ; hyp guard 1*mono$10$mono$1$i$j$k ; goal 1*mono$10$mono$1$i$j$k ; rule R1 1 1
obligation 2 ; hyp guard 1*i -1*j ; hyp guard -1*i 1*j ; hyp guard 1*mono$10$mono$1$i$j$k ; goal 1*mono$10$mono$1$i$j$k ; rule R12 1 2 0 1
```

#### Q17. An equality without the factor 1

Decision: R2 is accepted when no image is needed. R12 is refused. X = `0` is treated in the same way. Section 4.6.

R2 with X = 2a - 2b and K = 1:
```accepted
obligation 1 ; hyp guard 1*c ; goal 1*c ; rule R1 1 1
obligation 2 ; hyp guard 2*a -2*b ; hyp guard -2*a 2*b ; hyp guard 1*c ; goal 2*a -2*b 1*c ; rule R2 1 2 1 1
```

R12 with the same numbers:
```refused
obligation 1 ; hyp guard 1*c ; goal 1*c ; rule R1 1 1
obligation 2 ; hyp guard 2*a -2*b ; hyp guard -2*a 2*b ; hyp guard 1*c ; goal 2*a -2*b 1*c ; rule R12 1 2 1 1
```

#### Q18. The limits of a computed value

Decision: 1024 is computed, 1025 is not. Only the values f(n) are limited. Section 4.7.

F(1024):
```accepted
spec f 0 0 5 1 1 ; src f 0 0 5 1 1 ; app a f 1024
obligation 1 ; goal 1*a -5 ; rule R9 a 1 0 1
```

F(2) = 2^24 * 16 - 2^24 * 16 = 0. The products are far above 2^24:
```accepted
spec f 16777216 -16777216 0 16 16 ; src f 16777216 -16777216 0 16 16 ; app a f 2
obligation 1 ; goal 1*a ; rule R9 a 1 0 1
```

#### Q19. R3 without VAR in the goal

Decision: allowed. BASE and STEP then have the goal itself. Section 5.4.

VAR is v and the goal is c:
```accepted
obligation 1 ; hyp req 1*c ; goal 1*c ; rule R1 1 1
obligation 2 ; hyp req 1*c ; hyp guard 1*v ; goal 1*c ; rule R1 1 0 1
obligation 3 ; hyp req 1*c ; goal 1*c ; rule R3 v 1 2
```

#### Q20. The goal of R4

Decision: there is no condition on it. An `app` atom is allowed, and also a product, a cell or a sum that depends on VAR. The README says that these are refused; the kernel does not refuse
them, and that is sound. R11 refuses to use such a goal. Sections 5.6 and 5.9.

v * v >= 0 for 0 <= v < 3:
```accepted
mono mono$1$n$n n n ; mono mono$1$v$v v v
obligation 1 ; hyp guard 1*v ; hyp guard -1*v 2 ; goal 1*mono$1$v$v ; rule R16 1 1 0 0 1 1
obligation 2 ; goal 1*mono$1$v$v ; rule R4 v 3 1
```

The use of it at n:
```refused
mono mono$1$n$n n n ; mono mono$1$v$v v v
obligation 1 ; hyp guard 1*v ; hyp guard -1*v 2 ; goal 1*mono$1$v$v ; rule R16 1 1 0 0 1 1
obligation 2 ; goal 1*mono$1$v$v ; rule R4 v 3 1
obligation 3 ; hyp guard 1*n ; hyp guard -1*n 2 ; goal 1*mono$1$n$n ; rule R11 v 2 1*n
```

#### Q22. The form W of R11

Decision: a name of W may occur in the goal of BODY, and the terms are added up. W may not contain an `app` or a `mono` atom; it may contain a `cell` or a `rapp` atom, also one that
depends on VAR. An `app` atom inside the argument of an `app` atom is refused, as in the pair form of R3. Section 5.9.

goal(BODY) = n + v and W = n:
```accepted
obligation 1 ; hyp req 1*n ; hyp guard 1*v ; hyp guard -1*v 2 ; goal 1*n 1*v ; rule R1 1 1 0 1
obligation 2 ; hyp req 1*n ; goal 1*n 1*v ; rule R4 v 3 1
obligation 3 ; hyp req 1*n ; hyp guard -1*n 2 ; goal 2*n ; rule R11 v 2 1*n
```

W is a cell whose index is VAR:
```accepted
cell a reg 0 1*v
obligation 1 ; hyp guard 1*v ; hyp guard -1*v 2 ; goal 1*v ; rule R1 1 0 1
obligation 2 ; goal 1*v ; rule R4 v 3 1
obligation 3 ; hyp guard 1*a ; hyp guard -1*a 2 ; goal 1*a ; rule R11 v 2 1*a
```

W is an `app` atom:
```refused
spec f 1 0 1 0 1 ; src f 1 0 1 0 1 ; app a f 1*k
obligation 1 ; hyp guard 1*v ; hyp guard -1*v 2 ; goal 1*v ; rule R1 1 0 1
obligation 2 ; goal 1*v ; rule R4 v 3 1
obligation 3 ; hyp guard 1*a ; hyp guard -1*a 2 ; goal 1*a ; rule R11 v 2 1*a
```

#### Q24. I = J in R16

Decision: allowed. Section 5.13.

The square of a hyp:
```accepted
mono mono$1$a$a a a
obligation 1 ; hyp guard 1*a ; goal 1*mono$1$a$a ; rule R16 1 1 0 1 1
```

#### Q25. Several R14 with one goal

Decision: all are tried. Section 6.

The case fact of obligation 2 is there, that of obligation 1 is not:
```accepted
cell o reg 0 1*k ; cell n reg 1 1*k ; store reg 0 1 s 7
obligation 1 ; hyp guard -1*k 1*s -1 ; goal 1*n -1*o ; rule R14 0 0 o n
obligation 2 ; hyp guard 1*k -1*s -1 ; goal 1*n -1*o ; rule R14 1 0 o n
obligation 3 ; hyp guard 1*k -1*s -1 ; hyp cell 1*n -1*o ; goal 1*n -1*o ; rule R1 0 1 1
```

#### Q26. The size of one sum

Decision: one R9 may have 95 certificate numbers. The kernel has room for 1024 entries in one sum, counted with repetition. Only R16 can pass it, and the verdict is then "over a limit".
Section 5.13.

Run: an R16 with 64 hyps of 13 to 15 terms and a product, 1024 entries: accepted. The same with one more term: exit 71 with the old kernel, a message now. Finding F2 tells how to build it.

#### Q27. The number of declarations

Decision: 8 `spec`, 256 `app`, 64 `mono`, 64 `cell`, 32 `store`, 32 `rapp`. A name has no limit. Section 9. Each number was run at the limit and one above it.

### 11.4 Questions about output and bytes

#### Q4. The order of the `assume` lines

Decision: the first occurrence in the file. Section 1.2.

The output is `assume req 1*z`, `assume ens 1*a`, `assume inv 1*z`, `proved 1`:
```accepted
obligation 1 ; hyp req 1*z ; hyp ens 1*a ; hyp guard 1*q ; hyp inv 1*z ; hyp req 1*z ; goal 0 ; rule R1 0 0 0 0 0 1
```

#### Q5. Bytes and empty texts

Decision: section 2.1. Run: `what ` with an empty text, and a text with the bytes 255, 0 and 13: accepted. `what` without the space, a last line without a newline, a carriage return at the end
of every line, an empty line between two obligations: malformed.

### 11.5 What is not settled

The 27 questions are decided. Section 11.6 has the questions that came up when the second checker was written. These points are decided from the source alone and were not run:

- that the sums of the rules other than R16 stay below 1024 entries (computed in section 9);
- that the forms and terms that one rule computes fit in the room left by the largest file (F3); it was run for R2, R5 and R11.

And one point cannot be settled by any reading: whether the rules here repeat a mistake of the kernel. The mutants of P3, whose truth is known without a checker, settle it.

### 11.6 Open questions found while the second checker was written (P1 to P4)

The author of `tools/crosskernel/check.py` read this document and not the kernel. In none of these cases does a checker accept anything, or accept something false.
They wait for a decision. The reading that `check.py` uses now is given.

- Q28. One line has two faults, one that is malformed and one that is over a limit. Which verdict? Examples: `goal 99999999x`, and 16 names of which the 16th is out of order.
  Section 2.3 and section 9 do not give an order. `check.py` says malformed for both, the kernel says over a limit. No file of the comparison has such a line.
- Q29. An obligation is refused and a later R16 has a sum of more than 1024 entries. Section 1.1 says that a refused obligation does not stop the check; section 5.13 says that
  the long sum is over a limit. `check.py` gives over a limit for the file and prints no refused obligation.
- Q30. The line number of a fault that no single line has: a circle, a name declared by two kinds of line, a file that is too large, a `spec` line without `src` at the end of the
  file. Only the last one is described (F6). `check.py` uses the last line it has read. The comparison does not test line numbers; it prints a note when they differ.
- Q31. R2 with a hyp of this obligation that has no image because a product is not declared. Section 4.5 says that the rule refuses the obligation; section 5.2 asks only that each hyp of
  BODY is a hyp or an image. `check.py` follows 5.2: such a hyp gives no image, and the obligation is refused only when BODY needs that image. This is sound, because an image that is
  not there is not used.

Conditions of this document that follow from others, so that `check.py` has no separate test for them: no `spec` line after an `app` line (an `app` line needs its function and all
`src` lines before it); VAR of R11 is not a declared name (BODY was accepted with the same VAR).

## 12. State of the acceptance test of P0

1. Every line kind and every rule that occurs in a `.oblig` file of the repository has a section. Checked now against the 167 tracked files: the line kinds `spec`, `src`, `app`,
   `mono`, `cell`, `store`, `rapp`, `pair` and the rules R1, R2, R3, R4, R5, R9, R11, R12, R13, R14, R15, R16. No other occurs.
2. A second reader decides the 27 files of `rux/tests/proof/accept` and at least one mutant for each rule by hand, with this document only. Not done. Nothing in section 11
   stops it any more. The reader must not be the author of the decisions.

The five gaps that the plan lists are closed: `rapp` in section 3.6, R15 in 5.12, the three forms of R9 in 5.8, the numbers of declarations in section 9, the four verdicts in section 1.

## 13. Findings about the kernel

Found with the kernel of commit 739d1f92, and corrected on 2026-12-26. The first paragraphs of each finding describe the old kernel; the line that begins with "Corrected"
says what the kernel does now. F1 was a soundness fault. No other finding let the kernel accept a false claim. The tests are the files of `rux/tests/proof/format`,
run by `rux/check_oblig_format.sh`.

### F1. A name that occurs twice in a linear form is accepted (soundness)

The old kernel accepted `1*a 1*a`. The README and section 2.3 say that no name repeats, and a remark in the source says that the parser refuses it. The cause: the parser asks
whether the name before is smaller than the new one, and `ob::less` answers yes for two equal names.

Most rules stay right with a repeated name, because they add the terms up. R4 does not: it compares the bound HI - 1 - VAR term by term, and each term of the hyp only has to occur
somewhere in HI. With HI = a + b the hyp `1*a 1*a -1*v -1` passes as the bound. Then R4 claims for v < a + b what BODY shows only for v < 2a. Obligation 3 has no repeated
name, and it is false for a = 0 and b = 1:
```malformed
obligation 1 ; hyp guard 1*a 1*a -1*v -1 ; hyp guard 1*v ; goal 2*a -1*v -1 ; rule R1 1 0 1
obligation 2 ; goal 2*a -1*v -1 ; rule R4 v 1*a 1*b 1
obligation 3 ; hyp guard 0 ; hyp guard 1*a 1*b -1 ; goal 2*a -1 ; rule R11 v 2 0
```

The right verdict is malformed, at the first hyp line.

The fault can be driven to the end: with the old kernel this file proved -1 >= 0 without any hyp, and printed no `assume` line. a is F(0) = 0
and b is F(1) = 1.

```malformed
spec f 0 0 0 0 1 ; src f 0 0 0 0 1 ; app a f 0 ; app b f 1
obligation 1 ; hyp guard 1*a 1*a -1*v -1 ; hyp guard 1*v ; goal 2*a -1*v -1 ; rule R1 1 0 1
obligation 2 ; goal 2*a -1*v -1 ; rule R4 v 1*a 1*b 1
obligation 3 ; hyp guard 0 ; hyp guard 1*a 1*b -1 ; goal 2*a -1 ; rule R11 v 2 0
obligation 4 ; hyp guard 0 ; hyp guard -1*a -1*b ; hyp guard 1*a ; goal 2*a -1 ; rule R9 b b 1 1 0 1 1 0 0 1 0 0
obligation 5 ; hyp guard 0 ; hyp guard -1*a -1*b ; hyp guard -1*a -1 ; goal 2*a -1 ; rule R9 a 0 0 1 1 0 0
obligation 6 ; hyp guard 0 ; hyp guard -1*a -1*b ; goal 2*a -1 ; rule R5 1*a 4 5
obligation 7 ; hyp guard 0 ; goal 2*a -1 ; rule R5 1*a 1*b -1 3 6
obligation 8 ; hyp guard 1*a ; hyp guard -1*a ; hyp guard 0 ; goal -1 ; rule R2 1 2 -2 7
obligation 9 ; hyp guard 0 ; hyp guard 1*a ; hyp guard 1*a -1 ; goal -1 ; rule R9 a a 1 1 0 0 1 0 0 0 1 0
obligation 10 ; hyp guard 1*a ; hyp guard 0 ; goal -1 ; rule R5 -1*a 8 9
obligation 11 ; hyp guard 0 ; hyp guard -1*a -1 ; goal -1 ; rule R9 a a 1 1 0 1 0 0 1 0 0
obligation 12 ; hyp guard 0 ; goal -1 ; rule R5 1*a 10 11
obligation 13 ; hyp guard -1 ; goal -1 ; rule R1 1 0
obligation 14 ; goal -1 ; rule R5 0 12 13
```

How far it reaches today: no linear form with a repeated name was found in the 167 tracked `.oblig` files, nor in 3411 files that the generator wrote for the 1944 tracked `.rux`
programs (`--oblig`, `--oblig-jumps`, `--oblig-data`; runs without output are not counted). So no proof in the repository was seen to rest on it. A wrong generator or a certificate
written by hand could use it.

Corrected: `ob::lin` refuses the line when the new name is the name before, with `linear form is not canonical`. Tests: `repeat_r4_bound`, `repeat_false_goal`, `repeat_goal`.

### F2. A right R16 can stop the kernel with a trap

With the old kernel an R16 inside all other limits ended with exit 71 and without a text when its sum has more than 1024 entries (section 5.13). To build one: 64 hyps of 15 terms, hyp 2 replaced by
a form of 3 other names, the 45 `mono` lines for the products, and I = 1, J = 2: 1026 entries. Nothing false is accepted. The largest number of terms seen in the hyps and the goal of one generated
obligation is 120.

Corrected: the limit stays, and the kernel gives a message. Tests: `r16_sum_1024` (accepted), `r16_sum_1025`.

### F3. The room for forms and terms can be full during the check

The old kernel had room for 270336 linear forms and 1048576 terms. The forms that R2, R9, R11, R12 and the pair form of R3 compute use the same room,
and the kernel did not test it in time. Three files below 4 MiB ended with exit 71:

- 4096 obligations with 64 hyps each and rule R5, and two `cell` lines: 270337 forms in the file. The README counts 66 forms for each obligation and forgets the declarations.
- 4096 obligations with 64 hyps each and rule R2, and two `cell` lines. The forms of the file have room, and `--print` works; the forms that R2 makes do not.
- 4096 obligations with rule R11 and forms of 14 terms (3843433 bytes): the terms do not have room.

Nothing false was accepted.

Corrected: the room for forms is 271360, more than a file inside the limits can need, and the forms that a rule computes are thrown away after each obligation. The three files are
accepted, so the row of 270336 linear forms is taken out of the table of section 9: it was a limit of the room and not of the format. Tests: `room_forms_r5`, `room_forms_r2`, `room_terms_r11`.

### F4. Two malformed last lines stopped the kernel with a trap

```malformed
obligation 1 ; goal 0 ; rule R11 v 1
```

```malformed
mono a bbbbbbbbb c
```

The old kernel read past the end of the input: exit 71 and no text. When another obligation followed, both were malformed with a text.

Corrected: `bad arguments of the rule` for the first, and the text for a wrong `mono` name for the second, also when another line follows. Tests: `last_r11`, `last_mono`.

### F5. A file above 8 MiB gave exit 74 without a text

Between 4 MiB and 8 MiB the message was there. Above it, the input had no room and the program ended before it could write one. The right verdict is "over a limit".

Corrected: the kernel reads its input itself and stops with the message when it has read more than 4 MiB. The limit is the same. An input that cannot be read (a closed stdin, a
directory) gave `proved 0`; now it gives `oblig: the input cannot be read` and exit 3. Tests: `size_8mib`, `size_4mib_1`, `size_4mib` (accepted).

### F6. A `spec` line without its `src` line was accepted at the end of the file

```malformed
spec f 1 1 0 0 1
```

The comparison of `spec` and `src` was only asked for when another line followed. The file has no obligation, so nothing false was accepted.

Decision and correction: malformed, as section 2.4 says, with `the file ends before the source line of a spec function` and the number of the last line. The rule for the text is then
the same with and without a next line. Test: `src_missing_end`.

### F7. A space at the end of a rule line without numbers

`rule R1 ` with a space at the end, and in the same way `rule R16 1 1 ` and `rule R9 a `, was refused and not malformed. With numbers before the space it was malformed. This document says
malformed in both cases (section 2.1). No file was accepted because of it.

Corrected: malformed, with `certificate coefficient is not a natural number`, the text for a space after the numbers. `rule R1` without a space is still refused, for the wrong count.
Tests: `space_r1`, `space_r9`, `space_r16`.

### F8. Messages that did not name the fault

The 65th `cell` line and the 33rd `store` line gave the text for a malformed line, and the 33rd `rapp` line gave the text for a wrong `rapp`. The text for an unknown rule said "expected 'rule R1' to
'rule R5'", although there are twelve rules.

Corrected: `more than 64 cells`, `more than 32 stores`, `more than 32 rapps`, and `expected a rule: R1 to R5, R9, or R11 to R16`. The limit is tested before the rest of the line, as for `app`
and `mono`. Tests: `cells_257`, `stores_129`, `rapps_129`, `rule_unknown`. D-P122: the limits are 256 cells and 128 stores since 2027-01-02.

### Refusals of true claims that are not faults

They matter only for an equal verdict: the bound of section 4.5 depends on the order of I and J; the first of two names with one meaning is taken; an R14 with a constant store index and a named read
index is refused; W of R11 may not contain an `app` or a `mono` atom.
