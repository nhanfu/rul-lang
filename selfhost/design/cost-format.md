# Laws and cost in the `.oblig` format

Part B of `crosskernel-and-cost.md`. This file extends `oblig-format.md`; what is not said here is as it is there. The first author has read the Rux kernel,
so this text is not independent of it. The author of the second checker (`selfhost/crosskernel/check.py`) works from this file and `oblig-format.md` only.

A file without the lines and words of this document has the same meaning, the same verdict and the same output as before.

The examples have the form of section 10 of `oblig-format.md`: ` ; ` is a newline, the lines `at`, `what`, `note` and `help` are left out, and the word after the
three backticks is the verdict. `selfhost/crosskernel/test_extension.py` runs all of them with both checkers.

## 1. The functions `min` and `ilog2`

```
DECL  = ... | GHOST
GHOST = "ilog2 " NAME " " LIN
      | "min " NAME " " LIN " | " LIN
```

| Line | Meaning |
|---|---|
| `ilog2 NAME LIN` | NAME is the largest k with 2^k <= LIN, when LIN >= 1. For LIN <= 0 NAME is some integer about which no rule says anything; it is the same integer wherever LIN has the same value |
| `min NAME A | B` | NAME is the smaller of A and B |

- `max(a, b)` has no line. It is written `a + b - min(a, b)` (law `max_from_min` of `math-library.md`).
- `pow2` has no line. It is any `spec` function with the five numbers `2 0 0 1 2`.
- Place in the file: as `mono` (section 2.4 of `oblig-format.md`): after every `spec` line has its `src` line, before the first obligation, in any order with
  `app`, `mono`, `rapp`, `cell` and `store`. In the printed form they stand after the `app` lines and before the `mono` lines, in the order of the file.
- A name is declared at most once over all `app`, `mono`, `cell`, `rapp`, `ilog2` and `min` lines, and all of them together have no circle (section 3.7 there). The
  arrows from NAME go to the names in LIN, or in A and in B.
- A fault of such a line (a missing LIN, a missing ` | `, a LIN that is not canonical) is malformed.
- At most 64 `ilog2` and `min` lines together; the 65th is over a limit. Message of the kernel: `more than 64 ilog2 and min lines`.

An atom of these lines is a declared name. Where the old rules speak about declared names:

| Place in `oblig-format.md` | Rule for an `ilog2` or `min` atom |
|---|---|
| 4.4 dependence | it depends on VAR when a form of its line does |
| 4.5, 4.6 product, image | an ordinary name, as a `cell` |
| 5.4, 5.5, 5.6 (R3, R4) | as a `mono`: a hyp or a claim that depends on VAR through it is refused. One that does not depend on VAR is allowed, also in the argument of an `app` atom |
| 5.8 (R9) | an ordinary name |
| 5.9 (R11) | allowed in W, as a `cell`. goal(BODY) must not depend on VAR through it |

## 2. Rule R17: a law

```
RULE = ... | "R17 min_eq_left "  DIR " " NAME
           | "R17 min_eq_right " DIR " " NAME
           | "R17 ilog2_nonneg " NAME
           | "R17 pow2_ilog2_le " NAME " " NAME
           | "R17 lt_pow2_ilog2 " NAME " " NAME
```

The laws are the rows of `math-library.md` with these names. No other row is a law of the format. DIR is 0 or 1. The first NAME is M or L, the second is P.

| Law | Condition: a hyp of the obligation is identically | The goal is identically |
|---|---|---|
| `min_eq_left`, M = min(A, B) | B - A | DIR 0: M - A. DIR 1: A - M |
| `min_eq_right`, M = min(A, B) | A - B | DIR 0: M - B. DIR 1: B - M |
| `ilog2_nonneg`, L = ilog2(N) | N - 1 | L |
| `pow2_ilog2_le`, L = ilog2(N), P = F(L) | N - 1 | N - P |
| `lt_pow2_ilog2`, L = ilog2(N), P = F(L + 1) | N - 1 | P - N - 1 |

1. M is the name of a `min` line, L the name of an `ilog2` line, P the name of an `app` line. Otherwise the file is malformed.
2. The function F of P has the five numbers `2 0 0 1 2` in its `spec` line. Its name does not matter. Otherwise the obligation is refused.
3. The argument of P is identically L, or L + 1 in the last row. Otherwise refused.
4. The condition is a hyp, with any tag. The checker does not look for it in another form: `1*n -5` does not give `1*n -1`. When the condition is a
   constant, that constant is a hyp line too.
5. The goal is identically the form of the table.

An unknown law name, a DIR other than 0 and 1, and a missing or extra word are malformed. An obligation with rule R17 is a good reference (section 4.1 there).

## 3. The tag `law`: a fact shown by an earlier obligation

```
TAG = ... | "law"
```

A hyp h with the tag `law` of obligation N needs an earlier obligation M < N such that:

1. M was accepted, and its rule is not R3 (in either form) and not R4.
2. The goal of M equals h.
3. Every hyp of M is, as a linear form, a hyp of N that has a tag other than `cell` and `law`, or a hyp of N that has the tag `law` and stands before h in the list of N.

When several earlier obligations have the goal h, all are tried. The check runs for every obligation, whatever its rule, as the one of section 6 there.

Why it holds: go through the `law` hyps of N in their order. Each follows from the unchecked hyps and the `law` hyps before it. Without the word "before" two
hyps could support each other. A `cell` hyp is not allowed in point 3, because its case fact may be a `law` hyp.

A `law` hyp follows from the other hyps of its obligation. So where a rule compares the hyps of a child (BODY, BASE, STEP, B1, B2, and so on) with the hyps of the parent, a hyp of
the child with the tag `law` is left out: it need not be a hyp of the parent, and in "exactly" (R3, R4) it is not counted as an additional one. This holds for R2, R3, R4,
R5, R11 and R12. In the other direction nothing changes: a hyp of the parent that the child must have (R3, R4) must be there with any tag.

A `law` hyp is not listed by `assume`.

## 4. Examples of sections 1 to 3

### 4.1 Accepted

```accepted
min m 1*a | 1*b
obligation 1 ; hyp guard -1*a 1*b ; goal -1*a 1*m ; rule R17 min_eq_left 0 m
```
```accepted
min m 1*a | 1*b
obligation 1 ; hyp guard 1*a -1*b ; goal 1*b -1*m ; rule R17 min_eq_right 1 m
```
```accepted
min m 3 | 5
obligation 1 ; hyp guard 2 ; goal 1*m -3 ; rule R17 min_eq_left 0 m
```
```accepted
ilog2 l 1*n
obligation 1 ; hyp req 1*n -1 ; goal 1*l ; rule R17 ilog2_nonneg l
```
```accepted
spec pow2 2 0 0 1 2 ; src pow2 2 0 0 1 2 ; app p pow2 1*l ; ilog2 l 1*n
obligation 1 ; hyp req 1*n -1 ; goal 1*n -1*p ; rule R17 pow2_ilog2_le l p
```
```accepted
spec power 2 0 0 1 2 ; src power 2 0 0 1 2 ; app p power 1*l 1 ; ilog2 l 1*n
obligation 1 ; hyp req 1*n -1 ; goal -1*n 1*p -1 ; rule R17 lt_pow2_ilog2 l p
```
min(a, b) <= a by two cases. The children have a `law` hyp that the parent lacks.
```accepted
min m 1*a | 1*b
obligation 1 ; hyp guard -1*a 1*b ; goal 1*a -1*m ; rule R17 min_eq_left 1 m
obligation 2 ; hyp guard 1*a -1*b ; goal 1*b -1*m ; rule R17 min_eq_right 1 m
obligation 3 ; hyp guard 1*a -1*b -1 ; goal 1*a -1*b ; rule R1 1 1
obligation 4 ; hyp guard 1*a -1*b -1 ; hyp law 1*a -1*b ; hyp law 1*b -1*m ; goal 1*a -1*m ; rule R1 0 1 1 1
obligation 5 ; goal 1*a -1*m ; rule R5 -1*a 1*b 1 4
obligation 6 ; hyp law 1*a -1*m ; hyp guard 1*m -7 ; goal 1*a -7 ; rule R1 1 1 1
```
A step of R3 with an additional `law` hyp.
```accepted
obligation 1 ; goal 1 ; rule R1 1
obligation 2 ; hyp guard 1*k 1 ; hyp guard 1*k ; goal 1*k 5 ; rule R1 1 0 1
obligation 3 ; hyp guard 1*k 1 ; hyp guard 1*k ; hyp law 1*k 5 ; goal 1*k 2 ; rule R1 1 0 0 1
obligation 4 ; goal 1*k 1 ; rule R3 k 1 3
```
An `ilog2` atom in the argument of an `app` atom that R3 replaces, and in W of R11.
```accepted
spec c 1 0 0 1 1 ; src c 1 0 0 1 1 ; app x c 1*d 1*l ; app y c 1*d 1*l 1 ; app z c 1*d 1*l 2 ; app x0 c 1*l ; app y0 c 1*l 1 ; app q c 1*k ; ilog2 l 1*n
obligation 1 ; hyp req 1*x0 ; hyp req 1*y0 ; goal 1*x0 ; rule R1 1 0 1
obligation 2 ; hyp req 1*x0 ; hyp req 1*y0 ; goal 1*y0 ; rule R1 0 1 1
obligation 3 ; hyp req 1*x0 ; hyp req 1*y0 ; hyp guard 1*x ; hyp guard 1*y ; hyp guard 1*d ; goal 1*y ; rule R1 0 0 0 1 0 1
obligation 4 ; hyp req 1*l ; hyp guard 1*d ; goal 1*d 1*l ; rule R1 1 1 1
obligation 5 ; hyp req 1*x0 ; hyp req 1*y0 ; hyp req 1*l ; hyp guard 1*x ; hyp guard 1*y ; hyp guard 1*d ; hyp law 1*d 1*l ; goal 1*z ; rule R9 z y x 0 0 0 0 1 0 0 1 0 1
obligation 6 ; hyp req 1*x0 ; hyp req 1*y0 ; hyp req 1*l ; hyp guard 1*x ; hyp guard 1*y ; hyp guard 1*d ; goal 1*y ; rule R1 0 0 0 0 1 0 1
obligation 7 ; hyp req 1*x0 ; hyp req 1*y0 ; hyp req 1*l ; goal 1*x ; pair 1*y ; rule R3 d 1 6 2 5
obligation 8 ; hyp req 1*x0 ; hyp req 1*y0 ; hyp req 1*l ; hyp guard 1*k -1*l ; goal 1*q ; rule R11 d 7 1*k -1*l
```

### 4.2 Refused

The condition is missing, is another form, or has the other direction.
```refused
min m 1*a | 1*b
obligation 1 ; goal -1*a 1*m ; rule R17 min_eq_left 0 m
```
```refused
ilog2 l 1*n
obligation 1 ; hyp req 1*n ; goal 1*l ; rule R17 ilog2_nonneg l
```
```refused
ilog2 l 1*n
obligation 1 ; hyp req 1*n -5 ; goal 1*l ; rule R17 ilog2_nonneg l
```
```refused
min m 1*a | 1*b
obligation 1 ; hyp guard 1*a -1*b ; goal -1*a 1*m ; rule R17 min_eq_left 0 m
```
The goal is off by one, or has the other direction.
```refused
min m 1*a | 1*b
obligation 1 ; hyp guard -1*a 1*b ; goal -1*a 1*m -1 ; rule R17 min_eq_left 0 m
```
```refused
min m 1*a | 1*b
obligation 1 ; hyp guard -1*a 1*b ; goal 1*a -1*m ; rule R17 min_eq_left 0 m
```
```refused
spec pow2 2 0 0 1 2 ; src pow2 2 0 0 1 2 ; app p pow2 1*l ; ilog2 l 1*n
obligation 1 ; hyp req 1*n -1 ; goal 1*n -1*p -1 ; rule R17 pow2_ilog2_le l p
```
```refused
spec pow2 2 0 0 1 2 ; src pow2 2 0 0 1 2 ; app p pow2 1*l ; ilog2 l 1*n
obligation 1 ; hyp req 1*n -1 ; goal -1*n 1*p -1 ; rule R17 lt_pow2_ilog2 l p
```
Another `pow2`: one number of the recurrence is changed. The first would prove 3 * 3 <= 4 for n = 4.
```refused
spec pow2 3 0 0 1 3 ; src pow2 3 0 0 1 3 ; app p pow2 1*l ; ilog2 l 1*n
obligation 1 ; hyp req 1*n -1 ; goal 1*n -1*p ; rule R17 pow2_ilog2_le l p
```
```refused
spec pow2 2 0 0 1 3 ; src pow2 2 0 0 1 3 ; app p pow2 1*l ; ilog2 l 1*n
obligation 1 ; hyp req 1*n -1 ; goal 1*n -1*p ; rule R17 pow2_ilog2_le l p
```
```refused
spec pow2 1 0 1 1 2 ; src pow2 1 0 1 1 2 ; app p pow2 1*l 1 ; ilog2 l 1*n
obligation 1 ; hyp req 1*n -1 ; goal -1*n 1*p -1 ; rule R17 lt_pow2_ilog2 l p
```
```refused
spec pow2 2 1 0 1 2 ; src pow2 2 1 0 1 2 ; app p pow2 1*l ; ilog2 l 1*n
obligation 1 ; hyp req 1*n -1 ; goal 1*n -1*p ; rule R17 pow2_ilog2_le l p
```
```refused
spec pow2 2 0 0 2 2 ; src pow2 2 0 0 2 2 ; app p pow2 1*l ; ilog2 l 1*n
obligation 1 ; hyp req 1*n -1 ; goal 1*n -1*p ; rule R17 pow2_ilog2_le l p
```
The power is taken at another logarithm.
```refused
spec pow2 2 0 0 1 2 ; src pow2 2 0 0 1 2 ; app p pow2 1*g ; ilog2 g 1*q ; ilog2 l 1*n
obligation 1 ; hyp req 1*n -1 ; goal 1*n -1*p ; rule R17 pow2_ilog2_le l p
```
A `law` hyp without an earlier obligation; one whose obligation is refused, needs a hyp that is missing, or is a claim for all values.
```refused
obligation 1 ; hyp law 1*x ; goal 1*x ; rule R1 1 1
```
```refused
obligation 1 ; goal 1*x ; rule R1 1
obligation 2 ; hyp law 1*x ; goal 1*x ; rule R1 1 1
```
```refused
obligation 1 ; hyp guard 1*x -1 ; goal 1*x ; rule R1 1 1
obligation 2 ; hyp law 1*x ; goal 1*x ; rule R1 1 1
```
```refused
obligation 1 ; goal 1 ; rule R1 1
obligation 2 ; hyp guard 1*k 1 ; hyp guard 1*k ; goal 1*k 2 ; rule R1 1 0 1
obligation 3 ; goal 1*k 1 ; rule R3 k 1 2
obligation 4 ; hyp law 1*k 1 ; goal 1*k 1 ; rule R1 1 1
```
A `law` hyp that supports itself, two that support each other, and one that rests on a `cell` hyp.
```refused
obligation 1 ; hyp guard 1*v ; hyp guard -1*v 2 ; goal -1*v 2 ; rule R1 0 1 1
obligation 2 ; goal -1*v 2 ; rule R4 v 3 1
obligation 3 ; hyp law -1*v 2 ; goal -1*v 2 ; rule R1 1 1
```
```refused
obligation 1 ; hyp guard 1*x ; goal 1*x ; rule R1 1 1
obligation 2 ; hyp law 1*x ; goal 1*x ; rule R1 1 1
```
```refused
obligation 1 ; hyp guard 1*x ; goal 1*x 1 ; rule R1 1 1
obligation 2 ; hyp guard 1*x 1 ; goal 1*x 2 ; rule R1 1 1
obligation 3 ; hyp law 1*x 2 ; hyp law 1*x 1 ; goal 1*x 2 ; rule R1 1 0 1
```
```refused
cell a0 bal 0 1*i ; cell a1 bal 1 1*i ; store bal 0 1 s 5
obligation 1 ; hyp guard -1*i 1*s -1 ; goal -1*a0 1*a1 ; rule R14 0 0 a0 a1
obligation 2 ; hyp guard -1*a0 1*a1 ; hyp guard 1*a0 ; goal 1*a1 ; rule R1 1 1 1
obligation 3 ; hyp guard -1*i 1*s -1 ; hyp guard 1*a0 ; hyp cell -1*a0 1*a1 ; hyp law 1*a1 ; goal 1*a1 ; rule R1 0 0 0 1 1
```
A `law` hyp whose condition is not in the list.
```refused
min m 1*a | 1*b
obligation 1 ; hyp guard -1*a 1*b ; goal 1*a -1*m ; rule R17 min_eq_left 1 m
obligation 2 ; hyp law 1*a -1*m ; goal 1*a -1*m ; rule R1 1 1
```
Point 3 counts a `law` hyp of M too: obligation 3 needs x + 1 >= 0 in its list.
```refused
obligation 1 ; hyp guard 1*x ; goal 1*x 1 ; rule R1 1 1
obligation 2 ; hyp guard 1*x ; hyp law 1*x 1 ; goal 1*x 2 ; rule R1 1 0 1
obligation 3 ; hyp guard 1*x ; hyp law 1*x 2 ; goal 1*x 2 ; rule R1 0 1 1
```
A hyp of a child that stands there with the tag `law` and with another tag counts for the other tag: the parent needs it.
```refused
obligation 1 ; hyp guard 1*x ; goal 1*x 1 ; rule R1 1 1
obligation 2 ; hyp guard 1*x 1 ; hyp guard 1*x ; hyp law 1*x 1 ; goal 1*x 2 ; rule R1 1 0 0 1
obligation 3 ; hyp guard 1*x ; goal 1*x 2 ; rule R5 1*x 2 2
```
The step of R3 lacks a hyp of the parent; a claim depends on VAR through a `min` or an `ilog2` atom.
```refused
min m 1*k | 0
obligation 1 ; goal 0 ; rule R1 1
obligation 2 ; hyp guard 1*m ; hyp guard 1*k ; goal 1*m ; rule R1 1 0 1
obligation 3 ; goal 1*m ; rule R3 k 1 2
```
```refused
ilog2 l 1*v
obligation 1 ; hyp guard 1*l ; hyp guard 1*v ; hyp guard -1*v 2 ; goal 1*l ; rule R1 1 0 0 1
obligation 2 ; hyp guard 1*l ; goal 1*l ; rule R4 v 3 1
```

### 4.3 Malformed

```malformed
min m 1*a 1*b
```
```malformed
min m 1*a | 
```
```malformed
min m 1*a|1*b
```
```malformed
ilog2 l
```
```malformed
ilog2 l 1*l
```
```malformed
ilog2 l 1*n ; ilog2 l 1*q
```
```malformed
min l 1*a | 1*b ; min l 1*a | 1*b
```
```malformed
min m 1*a | 1*l ; ilog2 l 1*m
```
```malformed
ilog2 l 1*n ; min l 1*a | 1*b
```
```malformed
mono mono$1$a$b a b ; ilog2 mono$1$a$b 1*n
```
```malformed
ilog2 l 1*n
obligation 1 ; hyp req 1*n -1 ; goal 1*l ; rule R17 ilog2_pow2 l
```
```malformed
ilog2 l 1*n
obligation 1 ; hyp req 1*n -1 ; goal 1*l ; rule R17 ilog2_nonneg m
```
```malformed
obligation 1 ; goal 1 ; rule R17
```
```malformed
ilog2 l 1*n
obligation 1 ; hyp req 1*n -1 ; goal 1*n -1*p ; rule R17 pow2_ilog2_le l p
```
```malformed
min m 1*a | 1*b
obligation 1 ; hyp guard -1*a 1*b ; goal -1*a 1*m ; rule R17 min_eq_left 2 m
```
```malformed
min m 1*a | 1*b
obligation 1 ; hyp guard -1*a 1*b ; goal -1*a 1*m ; rule R17 min_eq_left m
```
```malformed
ilog2 l 1*n
obligation 1 ; hyp req 1*n -1 ; goal 1*l ; rule R17 ilog2_nonneg l l
```
```malformed
obligation 1 ; goal 1 ; rule R1 1
ilog2 l 1*n
```

## 5. Cost lines

After the last obligation a file may have the third part: one block for each function with a cost clause.

```
FILE  = DECL* OBLIGATION* BLOCK*
BLOCK = HEAD PART PART* TOTAL
HEAD  = "cost " NAME " " NAT (" " NAME)* " | " LIN
TOTAL = "total " NAT " " NAT
PART  = "part " NAT " zero"
      | "part " NAT " one"
      | "part " NAT " seq " NAT " " NAT
      | "part " NAT " alt " NAT " " NAT " " NAT " " NAT " | " LIN
      | "part " NAT " loop " NAT " " NAT
      | "part " NAT " iter " NAT " " NAME " " NAT " " NAT " | " LIN
      | "part " NAT " call " NAME " " NAT " " NAT (" | " LIN)* " | " LIN
      | "part " NAT " self"
```

Section 7 has a second kind of block, for a lower bound. What this section says is about the upper kind.

A block says: a run of the function F that starts with its `requires` true takes at most LIN steps (the last LIN of HEAD). The claim is about the counting rules of section
B.3.2 of `crosskernel-and-cost.md`. That the parts describe the program is not checked by the kernel and by `check.py`: it is a claim of the generator, as a `store` line is. The
bridge compares it with the source.

| Line | Meaning |
|---|---|
| `cost F DEPTH P1 P2 ... | LIN` | F is the function, DEPTH the number of `@depth`, or 0 without it. P1, P2, ... are the parameters: the names of their values at entry. LIN is the clause |
| `part N zero` | nothing |
| `part N one` | one step |
| `part N seq A B` | part A, then part B |
| `part N alt A B O1 O2 | LIN` | part A or part B, at most LIN |
| `part N loop A K` | a loop with at most K iterations of part A (K is the constant of `@bound`) |
| `part N iter A V O1 O2 | LIN` | a loop with at most LIN iterations of part A. V is the number of completed iterations at the start of an iteration |
| `part N call G O1 O2 | A1 | A2 ... | LIN` | a call of G with the arguments A1, A2, ..., at most LIN |
| `part N self` | the function calls itself |
| `total A O` | part A is the body of F |

### 5.1 The value U of a part

U is a polynomial over whole numbers, compared in the normal form of 5.2.

| Part | U | Condition, besides 5.3 and 5.4 |
|---|---|---|
| `zero` | 0 | |
| `one` | 1 | |
| `seq A B` | U(A) + U(B) | |
| `alt A B O1 O2 | L` | L | goal(O1) = L - U(A); goal(O2) = L - U(B). O1 and O2 are closed |
| `loop A K` | 1 + K * (U(A) + 1) | S(A) = 0 |
| `iter A V O1 O2 | L` | 1 + L * (U(A) + 1) | S(A) = 0. V is not a parameter, not a declared name, and not the V of an earlier `iter` of the block. goal(O1) = L, and O1 is closed. goal(O2) = L - V - 1 |
| `call G O1 O2 | A1 ... | L` | L | G is not F, and an earlier block of the file is about G. The number of arguments is the number of parameters of G. goal(O1) = L - C, with C the clause of G where the arguments stand for the parameters. goal(O2) = L, and O2 is closed |
| `self` | 0 | DEPTH >= 1 |

S counts the calls of F to itself on one path: S(self) = 1; S(seq A B) = S(A) + S(B); S(alt A B) is the larger; 0 for the others.

At `total A O`: S(A) <= 1. With DEPTH = 0: goal(O) = LIN - U(A). With DEPTH >= 1: U(A) is a constant, and goal(O) = LIN - DEPTH * U(A). O is closed.

### 5.2 Normal form

A linear form becomes a polynomial: a sum of integer coefficients times products of atoms. Two polynomials are equal when every product has the same coefficient. Names are replaced:

- a `mono NAME A B` by the product of A and B;
- an `ilog2 NAME N` by the atom ilog2(the normal form of N). Two such atoms are the same when the arguments are equal;
- an `app NAME F N` by the atom F(the normal form of N), the same way; F counts by its name;
- a `min NAME A | B`: when B - A is a constant c, by A if c >= 0, by B if c < 0. Otherwise by the atom min(A, B); min(A, B) and min(B, A) are the same;
- a parameter of G at a call, inside the clause of G, by the normal form of its argument;
- any other name (also of a `cell`, a `rapp`, or a name of the form of a mono without a line) by itself.

Bounds: a coefficient of a normal form or of U is within -2^24 to 2^24; a product has at most 8 atoms (counted with repetition); a polynomial has at most 64 products (a constant that
is not 0 counts as one). When a form of a part, a U, or the form that a goal is compared with passes one of them, the part is refused. This holds for the end of each sum and each
product of two polynomials, not for the steps inside one.

### 5.3 Closed obligations and forms

- A form is closed for F when its normal form, and the arguments inside its atoms, have no other names than the parameters of F.
- Every L, and the clause of HEAD, is closed for F. The arguments A1, A2, ... need not be.
- An obligation is closed for F when each of its hyps has the tag `req` or `law`, and each hyp and the goal are closed for F.

Why closed: a part that is not reached must not lower the sum. `if n < 1 { return 0 }` before a loop with `iterations k <= n` is a run with n = -5 and a loop that would count -5
iterations. So L >= 0 must follow from the `requires` alone, not from the state at the loop. All U are then >= 0.

### 5.4 Numbers of parts and references

- The parts of a block have the numbers 1, 2, 3, ... in this order. A and B are smaller than N, and different.
- Every part except the last is used exactly once by a later part. The last part is used by `total`.
- O, O1, O2 are obligations of the file that were accepted, whose rule is not R3 (in either form) and not R4. O1 and O2 may be the same.
- F is not the name of an earlier block. The parameters are different names, and none is declared by a line of the second part of the file.
- DEPTH is at most 4096. A block has at most 8192 parts (message of the kernel when there are more: `more than 8192 parts in one cost block`), a file at most 1024 blocks (`more
  than 1024 cost blocks`) and at most 32768 parts, parameters and arguments together (`more than 32768 parts and arguments`). Above these the file is over a limit.

### 5.5 Verdicts and output

- Malformed: a line of another form, a block without HEAD or TOTAL, a line after TOTAL that is not a HEAD, a declaration or an obligation after the first HEAD, a number that is out of order,
  a reference to a part or an obligation that does not exist or is not smaller, A = B, a parameter that is twice in the list or declared, a V that is a parameter, declared, or the V of an earlier `iter` of the block, a DEPTH
  above 4096.
- Refused: everything else of 5.1, 5.3 and 5.4 that does not hold.
- The blocks are judged only when every obligation is accepted. The first thing that does not hold ends the check, with one line on stderr: ``error: the cost of `F` is not shown: PLACE``.
  PLACE is `head` (the name F has an earlier block, or the clause is not closed), `part N` (a condition of part N, or part N uses a part that is used already), or `total` (an earlier
  part is not used, A is not the last part, S, U or the goal). Blocks go in the order of the file, inside a block the head, the parts and the total in this order.
- A file is accepted when all its obligations and all its blocks are. Then the output has one more line for each block, after the `assume` lines and before `proved N`: `bound ` and the
  rest of the HEAD line.
- `--print` prints the blocks after the obligations, as they were read.

## 6. Examples of section 5

### 6.1 Accepted

One step.
```accepted
obligation 1 ; goal 0 ; rule R1 1
cost f 0 | 1 ; part 1 one ; total 1 1
```
A clause that is larger than needed; an empty body.
```accepted
obligation 1 ; goal 3 ; rule R1 1
cost f 0 | 3 ; part 1 zero ; total 1 1
```
`if` with one step in the first branch and two in the other.
```accepted
obligation 1 ; goal 1 ; rule R1 1
obligation 2 ; goal 0 ; rule R1 1
cost f 0 a#0 | 3 ; part 1 one ; part 2 one ; part 3 one ; part 4 one ; part 5 seq 3 4 ; part 6 alt 2 5 1 2 | 2 ; part 7 seq 1 6 ; total 7 2
```
A loop with `@bound(1000)` only: 1 + 1000 * (2 + 1) = 3001.
```accepted
obligation 1 ; goal 0 ; rule R1 1
cost f 0 n#0 | 3001 ; part 1 one ; part 2 one ; part 3 seq 1 2 ; part 4 loop 3 1000 ; total 4 1
```
The sum of B.5.1.
```accepted
obligation 1 ; hyp req 1*n#0 ; goal 1*n#0 ; rule R1 1 1
obligation 2 ; hyp inv 1*i#4 -1*k#5 ; hyp guard -1*i#4 1*n#0 -1 ; goal -1*k#5 1*n#0 -1 ; rule R1 1 1 1
obligation 3 ; hyp req 1*n#0 ; goal 0 ; rule R1 0 1
cost sum 0 n#0 | 3*n#0 4 ; part 1 one ; part 2 one ; part 3 seq 1 2 ; part 4 one ; part 5 one ; part 6 seq 4 5 ; part 7 iter 6 k#5 1 2 | 1*n#0 ; part 8 seq 3 7 ; part 9 one ; part 10 seq 8 9 ; total 10 3
```
Two nested loops: 1 + n * (1 + n * (1 + 1) + 1) = 2 * n * n + 2 * n + 1.
```accepted
mono mono$3$n#0$n#0 n#0 n#0
obligation 1 ; hyp req 1*n#0 ; goal 1*n#0 ; rule R1 1 1
obligation 2 ; hyp guard -1*k#1 1*n#0 -1 ; goal -1*k#1 1*n#0 -1 ; rule R1 1 1
obligation 3 ; hyp guard 1*n#0 -1*q#2 -1 ; goal 1*n#0 -1*q#2 -1 ; rule R1 1 1
obligation 4 ; goal 0 ; rule R1 1
cost f 0 n#0 | 2*mono$3$n#0$n#0 2*n#0 1 ; part 1 one ; part 2 iter 1 q#2 1 3 | 1*n#0 ; part 3 iter 2 k#1 1 2 | 1*n#0 ; total 3 4
```
A call: the clause of g is 3 * m + 1, so at 2 * n + 1 it is 6 * n + 4.
```accepted
obligation 1 ; hyp req 1*m#0 ; goal 3*m#0 ; rule R1 1 1
obligation 2 ; goal 0 ; rule R1 1
obligation 3 ; hyp req 1*n#0 ; goal 6*n#0 4 ; rule R1 1 1
cost g 0 m#0 | 3*m#0 1 ; part 1 one ; total 1 1
cost f 0 n#0 | 6*n#0 5 ; part 1 one ; part 2 call g 2 3 | 2*n#0 1 | 6*n#0 4 ; part 3 seq 1 2 ; total 3 2
```
A call in a loop: the argument i is not closed, the bound n of its cost is.
```accepted
mono mono$3$n#0$n#0 n#0 n#0
obligation 1 ; hyp req 1*m#0 ; goal 1*m#0 ; rule R1 1 1
obligation 2 ; hyp guard -1*i#1 1*n#0 -1 ; goal -1*i#1 1*n#0 ; rule R1 1 1
obligation 3 ; hyp req 1*n#0 ; goal 1*n#0 1 ; rule R1 1 1
obligation 4 ; hyp inv 1*i#1 -1*k#2 ; hyp guard -1*i#1 1*n#0 -1 ; goal -1*k#2 1*n#0 -1 ; rule R1 1 1 1
obligation 5 ; hyp req 1*n#0 ; goal 1*n#0 ; rule R1 1 1
obligation 6 ; goal 0 ; rule R1 1
cost g 0 m#0 | 1*m#0 1 ; part 1 one ; total 1 1
cost f 0 n#0 | 1*mono$3$n#0$n#0 2*n#0 1 ; part 1 call g 2 3 | 1*i#1 | 1*n#0 1 ; part 2 iter 1 k#2 5 4 | 1*n#0 ; total 2 6
```
Recursion: at most one call to itself on a path, 10 frames, two steps in each.
```accepted
obligation 1 ; goal 0 ; rule R1 1
cost f 10 n#0 | 20 ; part 1 one ; part 2 self ; part 3 zero ; part 4 alt 2 3 1 1 | 0 ; part 5 one ; part 6 seq 1 4 ; part 7 seq 6 5 ; total 7 1
```
The clause of g has a product, a `min` and an `ilog2`; the names at the call are other names with the same normal form. min(b, a) is min(a, b).
```accepted
min m 1*a | 1*b ; min w 1*y | 1*x ; ilog2 l 1*b ; ilog2 v 1*y ; mono mono$1$a$b a b ; mono mono$1$x$y x y
obligation 1 ; hyp req 1*l 1*m 1*mono$1$a$b -1 ; goal 1*l 1*m 1*mono$1$a$b -1 ; rule R1 1 1
obligation 2 ; goal 0 ; rule R1 1
obligation 3 ; hyp req 1*mono$1$x$y 1*v 1*w ; goal 1*mono$1$x$y 1*v 1*w ; rule R1 1 1
cost g 0 a b | 1*l 1*m 1*mono$1$a$b ; part 1 one ; total 1 1
cost f 0 x y | 1*mono$1$x$y 1*v 1*w ; part 1 call g 2 3 | 1*x | 1*y | 1*mono$1$x$y 1*v 1*w ; total 1 2
```
min(a, b) at a = x and b = x + 2 is x; pow2 at an argument.
```accepted
spec p 2 0 0 1 2 ; src p 2 0 0 1 2 ; app s p 1*a ; app t p 1*x ; min m 1*a | 1*b
obligation 1 ; hyp req 1*m 1*s -1 ; goal 1*m 1*s -1 ; rule R1 1 1
obligation 2 ; goal 0 ; rule R1 1
obligation 3 ; hyp req 1*t 1*x ; goal 1*t 1*x ; rule R1 1 1
cost g 0 a b | 1*m 1*s ; part 1 one ; total 1 1
cost f 0 x | 1*t 1*x ; part 1 call g 2 3 | 1*x | 1*x 2 | 1*t 1*x ; total 1 2
```
Closed obligations may use a `law` hyp.
```accepted
min m 1*a | 1*b
obligation 1 ; hyp req -1*a 1*b ; goal 1*a -1*m ; rule R17 min_eq_left 1 m
obligation 2 ; hyp req -1*a 1*b ; hyp req 1*m ; hyp law 1*a -1*m ; goal 1*a ; rule R1 0 1 1 1
cost f 0 a b | 1*a 1 ; part 1 one ; total 1 2
```

### 6.2 Refused

The clause is 1 too small: the goal of the last obligation is then false, or it is not the form of the table.
```refused
obligation 1 ; goal -1 ; rule R1 1
cost f 0 | 1 ; part 1 one ; part 2 one ; part 3 seq 1 2 ; total 3 1
```
```refused
obligation 1 ; goal 0 ; rule R1 1
cost f 0 | 1 ; part 1 one ; part 2 one ; part 3 seq 1 2 ; total 3 1
```
The goal does not have the last test of the loop, or the test of each iteration.
```refused
obligation 1 ; goal 0 ; rule R1 1
cost f 0 n#0 | 3000 ; part 1 one ; part 2 one ; part 3 seq 1 2 ; part 4 loop 3 1000 ; total 4 1
```
```refused
obligation 1 ; goal 0 ; rule R1 1
cost f 0 n#0 | 2001 ; part 1 one ; part 2 one ; part 3 seq 1 2 ; part 4 loop 3 1000 ; total 4 1
```
The goal has the smaller branch.
```refused
obligation 1 ; goal 0 ; rule R1 1
obligation 2 ; goal -1 ; rule R1 1
cost f 0 | 1 ; part 1 one ; part 2 one ; part 3 one ; part 4 seq 2 3 ; part 5 alt 1 4 1 2 | 1 ; total 5 1
```
```refused
obligation 1 ; goal 0 ; rule R1 1
cost f 0 | 1 ; part 1 one ; part 2 one ; part 3 one ; part 4 seq 2 3 ; part 5 alt 1 4 1 1 | 1 ; total 5 1
```
O2 of `iter`: the goal is LIN - V; another name than V; V is taken from another loop.
```refused
obligation 1 ; hyp req 1*n#0 ; goal 1*n#0 ; rule R1 1 1
obligation 2 ; hyp guard -1*k#5 1*n#0 ; goal -1*k#5 1*n#0 ; rule R1 1 1
obligation 3 ; goal 0 ; rule R1 1
cost f 0 n#0 | 1*n#0 1 ; part 1 zero ; part 2 iter 1 k#5 1 2 | 1*n#0 ; total 2 3
```
```refused
obligation 1 ; hyp req 1*n#0 ; goal 1*n#0 ; rule R1 1 1
obligation 2 ; hyp guard -1*i#5 1*n#0 -1 ; goal -1*i#5 1*n#0 -1 ; rule R1 1 1
obligation 3 ; goal 0 ; rule R1 1
cost f 0 n#0 | 1*n#0 1 ; part 1 zero ; part 2 iter 1 k#5 1 2 | 1*n#0 ; total 2 3
```
O1 of `iter` rests on the state at the loop. With n = -5 a part that is not reached would lower the sum.
```refused
obligation 1 ; hyp guard 1*n#0 ; goal 1*n#0 ; rule R1 1 1
obligation 2 ; hyp guard -1*k#5 1*n#0 -1 ; goal -1*k#5 1*n#0 -1 ; rule R1 1 1
obligation 3 ; goal 0 ; rule R1 1
cost f 0 n#0 | 1*n#0 1 ; part 1 zero ; part 2 iter 1 k#5 1 2 | 1*n#0 ; total 2 3
```
```refused
obligation 1 ; hyp ens 1*n#0 ; goal 1*n#0 ; rule R1 1 1
obligation 2 ; hyp guard -1*k#5 1*n#0 -1 ; goal -1*k#5 1*n#0 -1 ; rule R1 1 1
obligation 3 ; goal 0 ; rule R1 1
cost f 0 n#0 | 1*n#0 1 ; part 1 zero ; part 2 iter 1 k#5 1 2 | 1*n#0 ; total 2 3
```
A closed obligation has a hyp about a name that is not a parameter.
```refused
obligation 1 ; hyp req 1*n#0 ; hyp req 1*x#3 ; goal 1*n#0 ; rule R1 1 0 1
obligation 2 ; hyp guard -1*k#5 1*n#0 -1 ; goal -1*k#5 1*n#0 -1 ; rule R1 1 1
obligation 3 ; goal 0 ; rule R1 1
cost f 0 n#0 | 1*n#0 1 ; part 1 zero ; part 2 iter 1 k#5 1 2 | 1*n#0 ; total 2 3
```
A form that is not closed: the bound of a loop, the clause, the bound of a call, an argument inside an atom.
```refused
obligation 1 ; hyp req 1*m#4 ; goal 1*m#4 ; rule R1 1 1
obligation 2 ; hyp guard -1*k#5 1*m#4 -1 ; goal -1*k#5 1*m#4 -1 ; rule R1 1 1
obligation 3 ; goal 0 ; rule R1 1
cost f 0 n#0 | 1*m#4 1 ; part 1 zero ; part 2 iter 1 k#5 1 2 | 1*m#4 ; total 2 3
```
```refused
obligation 1 ; hyp req 1*x -1 ; goal 1*x -1 ; rule R1 1 1
cost f 0 n#0 | 1*x ; part 1 one ; total 1 1
```
```refused
ilog2 l 1*x
obligation 1 ; hyp req 1*l -1 ; goal 1*l -1 ; rule R1 1 1
cost f 0 n#0 | 1*l ; part 1 one ; total 1 1
```
```refused
obligation 1 ; hyp req 1*m#0 ; goal 1*m#0 ; rule R1 1 1
obligation 2 ; goal 0 ; rule R1 1
obligation 3 ; hyp req 1*i ; goal 1*i 1 ; rule R1 1 1
cost g 0 m#0 | 1*m#0 1 ; part 1 one ; total 1 1
cost f 0 n#0 | 1*i 1 ; part 1 call g 2 3 | 1*i | 1*i 1 ; total 1 2
```
A call: the clause of g with the argument is n + 1, not n; O2 is missing its hyp; the number of arguments; G has no block, or a later one; G is F.
```refused
obligation 1 ; hyp req 1*m#0 ; goal 1*m#0 ; rule R1 1 1
obligation 2 ; goal 0 ; rule R1 1
obligation 3 ; hyp req 1*n#0 ; goal 1*n#0 ; rule R1 1 1
cost g 0 m#0 | 1*m#0 1 ; part 1 one ; total 1 1
cost f 0 n#0 | 1*n#0 ; part 1 call g 2 3 | 1*n#0 | 1*n#0 ; total 1 2
```
```refused
obligation 1 ; hyp req 1*m#0 ; goal 1*m#0 ; rule R1 1 1
obligation 2 ; goal 0 ; rule R1 1
obligation 3 ; hyp guard 1*n#0 ; goal 1*n#0 1 ; rule R1 1 1
cost g 0 m#0 | 1*m#0 1 ; part 1 one ; total 1 1
cost f 0 n#0 | 1*n#0 1 ; part 1 call g 2 3 | 1*n#0 | 1*n#0 1 ; total 1 2
```
```refused
obligation 1 ; goal 0 ; rule R1 1
obligation 2 ; goal 1 ; rule R1 1
cost g 0 m#0 | 1 ; part 1 one ; total 1 1
cost f 0 n#0 | 1 ; part 1 call g 1 2 | 1 ; total 1 1
```
```refused
obligation 1 ; goal 0 ; rule R1 1
obligation 2 ; goal 1 ; rule R1 1
cost f 0 | 1 ; part 1 call g 1 2 | 1 ; total 1 1
```
```refused
obligation 1 ; goal 0 ; rule R1 1
obligation 2 ; goal 1 ; rule R1 1
cost f 0 | 1 ; part 1 call g 1 2 | 1 ; total 1 1
cost g 0 | 1 ; part 1 one ; total 1 1
```
```refused
obligation 1 ; goal 0 ; rule R1 1
obligation 2 ; goal 1 ; rule R1 1
cost f 0 | 1 ; part 1 call f 1 2 | 1 ; total 1 1
```
Two calls to itself on one path; one in a loop; a call to itself without `@depth`; DEPTH times the body is more; the body is not a constant.
```refused
obligation 1 ; goal 0 ; rule R1 1
cost f 10 n#0 | 10 ; part 1 self ; part 2 self ; part 3 seq 1 2 ; part 4 one ; part 5 seq 3 4 ; total 5 1
```
```refused
obligation 1 ; goal 0 ; rule R1 1
cost f 10 n#0 | 30 ; part 1 self ; part 2 loop 1 2 ; total 2 1
```
```refused
obligation 1 ; goal 0 ; rule R1 1
cost f 0 n#0 | 1 ; part 1 self ; part 2 one ; part 3 seq 1 2 ; total 3 1
```
```refused
obligation 1 ; goal 0 ; rule R1 1
cost f 10 n#0 | 9 ; part 1 self ; part 2 one ; part 3 seq 1 2 ; total 3 1
```
```refused
mono mono$3$n#0$n#0 n#0 n#0
obligation 1 ; hyp req 1*n#0 ; goal 1*n#0 ; rule R1 1 1
obligation 2 ; hyp guard -1*k#5 1*n#0 -1 ; goal -1*k#5 1*n#0 -1 ; rule R1 1 1
obligation 3 ; goal 0 ; rule R1 1
cost f 2 n#0 | 2*n#0 2 ; part 1 zero ; part 2 iter 1 k#5 1 2 | 1*n#0 ; total 2 3
```
A part that is not used, a part that is used twice, the last part is not the total.
```refused
obligation 1 ; goal 0 ; rule R1 1
cost f 0 | 1 ; part 1 one ; part 2 one ; total 2 1
```
```refused
obligation 1 ; goal 0 ; rule R1 1
cost f 0 | 3 ; part 1 one ; part 2 one ; part 3 seq 1 2 ; part 4 seq 1 3 ; total 4 1
```
```refused
obligation 1 ; goal 0 ; rule R1 1
cost f 0 | 1 ; part 1 one ; part 2 one ; part 3 seq 1 2 ; total 1 1
```
Two blocks about one function; an obligation that is refused; an obligation of rule R4.
```refused
obligation 1 ; goal 0 ; rule R1 1
cost f 0 | 1 ; part 1 one ; total 1 1
cost f 0 | 1 ; part 1 one ; total 1 1
```
```refused
obligation 1 ; hyp req 1*n#0 ; goal 2*n#0 -1 ; rule R1 1 1
cost f 0 n#0 | 2*n#0 ; part 1 one ; total 1 1
```
```refused
obligation 1 ; hyp req 1*n#0 -1 ; hyp guard 1*v ; hyp guard -1*v 2 ; goal 1*n#0 -1 ; rule R1 1 0 0 1
obligation 2 ; hyp req 1*n#0 -1 ; goal 1*n#0 -1 ; rule R4 v 3 1
cost f 0 n#0 | 1*n#0 ; part 1 one ; total 1 2
```

### 6.3 Malformed

```malformed
obligation 1 ; goal 0 ; rule R1 1
cost f 0 | 1 ; part 1 one
```
```malformed
obligation 1 ; goal 0 ; rule R1 1
cost f 0 | 1 ; total 1 1
```
```malformed
obligation 1 ; goal 0 ; rule R1 1
part 1 one ; total 1 1
```
```malformed
obligation 1 ; goal 0 ; rule R1 1
cost f 0 1 ; part 1 one ; total 1 1
```
```malformed
obligation 1 ; goal 0 ; rule R1 1
cost f | 1 ; part 1 one ; total 1 1
```
```malformed
obligation 1 ; goal 0 ; rule R1 1
cost f 0 | 1 ; part 2 one ; total 2 1
```
```malformed
obligation 1 ; goal 0 ; rule R1 1
cost f 0 | 1 ; part 1 two ; total 1 1
```
```malformed
obligation 1 ; goal 0 ; rule R1 1
cost f 0 | 1 ; part 1 one ; total 1 2
```
```malformed
obligation 1 ; goal 0 ; rule R1 1
cost f 0 | 1 ; part 1 one ; total 2 1
```
```malformed
obligation 1 ; goal 0 ; rule R1 1
cost f 0 | 2 ; part 1 one ; part 2 seq 1 1 ; total 2 1
```
```malformed
obligation 1 ; goal 0 ; rule R1 1
cost f 0 | 2 ; part 1 one ; part 2 seq 1 2 ; total 2 1
```
```malformed
obligation 1 ; goal 0 ; rule R1 1
cost f 0 n n | 1 ; part 1 one ; total 1 1
```
```malformed
ilog2 l 1*n
obligation 1 ; goal 0 ; rule R1 1
cost f 0 l | 1 ; part 1 one ; total 1 1
```
```malformed
obligation 1 ; hyp req 1*n#0 ; goal 1*n#0 ; rule R1 1 1
obligation 2 ; hyp guard -1 ; goal -1 ; rule R1 1 1
obligation 3 ; goal 0 ; rule R1 1
cost f 0 n#0 | 1*n#0 1 ; part 1 zero ; part 2 iter 1 n#0 1 2 | 1*n#0 ; total 2 3
```
Two loops with one counter: the inner loop would rest on the count of the outer one.
```malformed
mono mono$3$n#0$n#0 n#0 n#0
obligation 1 ; hyp req 1*n#0 ; goal 1*n#0 ; rule R1 1 1
obligation 2 ; hyp guard -1*k#1 1*n#0 -1 ; goal -1*k#1 1*n#0 -1 ; rule R1 1 1
obligation 3 ; hyp req 1*n#0 ; goal 0 ; rule R1 0 1
cost f 0 n#0 | 2*mono$3$n#0$n#0 2*n#0 1 ; part 1 one ; part 2 iter 1 k#1 1 2 | 1*n#0 ; part 3 iter 2 k#1 1 2 | 1*n#0 ; total 3 3
```
```malformed
cost f 0 | 1 ; part 1 one ; total 1 1
obligation 1 ; goal 0 ; rule R1 1
```
```malformed
obligation 1 ; goal 0 ; rule R1 1
cost f 0 | 1 ; part 1 one ; total 1 1
ilog2 l 1*n
```
```malformed
obligation 1 ; goal 0 ; rule R1 1
cost f 0 | 1 ; part 1 one ; total 1 1 ; part 2 one
```
```malformed
obligation 1 ; goal 0 ; rule R1 1
cost f 0 | 1 ; part 1 one 1 ; total 1 1
```
```malformed
obligation 1 ; goal 0 ; rule R1 1
cost f 5000 | 1 ; part 1 one ; total 1 1
```

## 7. Lower blocks

A lower block says that a run of a function takes **at least** a number of steps. It has the lines of section 5 and its own HEAD. What is not said here is as in section 5.

```
BLOCK = ... | LHEAD LPART LPART* TOTAL
LHEAD = "cost min " NAME (" " NAME)* " | " LIN
LPART = "part " NAT " zero"
      | "part " NAT " one"
      | "part " NAT " seq " NAT " " NAT
      | "part " NAT " alt " NAT " " NAT " " NAT " " NAT " | " LIN
      | "part " NAT " iter " NAT " " NAME " " NAT " " NAT " | " LIN
      | "part " NAT " call " NAME " " NAT " " NAT (" | " LIN)* " | " LIN
```

A line that begins with `cost min ` and has a NAME, not a NAT, as its next word is an LHEAD. So `cost min 0 a | 1` is a HEAD of section 5 for a function with the name `min`, and
`cost min min a | 1` is an LHEAD for it. The first NAME after `min` is F, the others are the parameters. There is no DEPTH. The parts `loop` and `self` do not stand in a lower block.

A block with a HEAD of section 5 is called an upper block here.

The block says: a run of F that starts with its `requires` true **and returns** takes at least LIN steps, the last LIN of LHEAD. A run that ends with a trap, a failed contract or an
exit of the program is not meant. That the parts describe the program is a claim of the generator, as in section 5.

### 7.1 The value U of a part

| Part | U | Condition, besides 5.3 and 5.4 |
|---|---|---|
| `zero` | 0 | |
| `one` | 1 | |
| `seq A B` | U(A) + U(B) | |
| `alt A B O1 O2 | L` | L | goal(O1) = U(A) - L; goal(O2) = U(B) - L. O1 and O2 are closed |
| `iter A V O1 O2 | L` | 1 + L * (U(A) + 1) | V as in 5.1. goal(O1) = L, and O1 is closed. goal(O2) = V - L |
| `call G O1 O2 | A1 ... | L` | L | G is not F, and an earlier **lower** block of the file is about G. The number of arguments is the number of parameters of G. goal(O1) = C - L, with C the clause of G where the arguments stand for the parameters. goal(O2) = L, and O2 is closed |

At `total A O`: goal(O) = U(A) - LIN. O is closed.

- `iter`: V is the number of completed iterations when the loop is left. O2 is about the state in which the loop is left, so its hyps are the facts there. It says that no run leaves the loop
  with fewer than L iterations.
- A function that is called and has no lower block counts 0: the generator writes no part for it, or `zero`.

Why L >= 0 is asked of `iter`: with a body that takes at least u steps and k >= L iterations, a run takes at least 1 + k * (u + 1). When u + 1 >= 0 this is at least 1 + L * (u + 1). When
u + 1 < 0, L >= 0 makes L * (u + 1) <= 0, and a run takes at least 1 step. So the L of an `alt` needs no condition of this kind. For `call` the condition is asked although the claim is true
without it: a claimed value below 0 is a mistake of the generator or of the clause.

Why closed: an `iter` or an `alt` inside a loop is used for every iteration, and its value goes into the sum of the function. The value must be right for the parameters at entry, not only
for the state at that place.

### 7.2 Upper and lower blocks together

- A function may have one upper and one lower block, in any order. "F is not the name of an earlier block" of 5.4 is asked among the blocks of the same kind.
- A `call` in an upper block needs an upper block of G, a `call` in a lower block a lower one. A block of the other kind is as no block: refused.
- The V of an `iter` is new in its own block. The other block of F may use the same names.
- The limits of 5.4 count both kinds together.

### 7.3 Verdicts and output

As in 5.5. The line of an accepted lower block is `bound ` and the rest of the LHEAD line, so it begins with `bound min F`. In the message for a block that is not shown, F is the function,
not the word `min`.

Malformed: a number among the names of LHEAD, an LHEAD without F, a part `loop` or `self` in a lower block.

### 7.4 Accepted

```accepted
obligation 1 ; goal 0 ; rule R1 1
cost min f | 1 ; part 1 one ; total 1 1
```
A clause that is smaller than needed, also below 0.
```accepted
obligation 1 ; goal 2 ; rule R1 1
cost min f | -1 ; part 1 one ; total 1 1
```
`if` with one step in the first branch and two in the other: the smaller one counts.
```accepted
obligation 1 ; goal 0 ; rule R1 1
obligation 2 ; goal 1 ; rule R1 1
cost min f a#0 | 2 ; part 1 one ; part 2 one ; part 3 one ; part 4 one ; part 5 seq 3 4 ; part 6 alt 2 5 1 2 | 1 ; part 7 seq 1 6 ; total 7 1
```
`if` without `else`.
```accepted
obligation 1 ; goal 0 ; rule R1 1
obligation 2 ; goal 1 ; rule R1 1
cost min f | 1 ; part 1 one ; part 2 one ; part 3 zero ; part 4 alt 2 3 2 1 | 0 ; part 5 seq 1 4 ; total 5 1
```
The sum of B.5.1: i counts from 0 to n, so the loop is left with k = i and i >= n.
```accepted
obligation 1 ; hyp req 1*n#0 ; goal 1*n#0 ; rule R1 1 1
obligation 2 ; hyp inv -1*i#4 1*k#5 ; hyp guard 1*i#4 -1*n#0 ; goal 1*k#5 -1*n#0 ; rule R1 1 1 1
obligation 3 ; hyp req 1*n#0 ; goal 0 ; rule R1 0 1
cost min sum n#0 | 3*n#0 4 ; part 1 one ; part 2 one ; part 3 seq 1 2 ; part 4 one ; part 5 one ; part 6 seq 4 5 ; part 7 iter 6 k#5 1 2 | 1*n#0 ; part 8 seq 3 7 ; part 9 one ; part 10 seq 8 9 ; total 10 3
```
From 2 to n: n - 2 iterations.
```accepted
obligation 1 ; hyp req 1*n#0 -2 ; goal 1*n#0 -2 ; rule R1 1 1
obligation 2 ; hyp inv -1*i#4 1*k#5 2 ; hyp guard 1*i#4 -1*n#0 ; goal 1*k#5 -1*n#0 2 ; rule R1 1 1 1
obligation 3 ; goal 0 ; rule R1 1
cost min f n#0 | 2*n#0 -3 ; part 1 one ; part 2 iter 1 k#5 1 2 | 1*n#0 -2 ; total 2 3
```
Two nested loops.
```accepted
mono mono$3$n#0$n#0 n#0 n#0
obligation 1 ; hyp req 1*n#0 ; goal 1*n#0 ; rule R1 1 1
obligation 2 ; hyp guard 1*k#1 -1*n#0 ; goal 1*k#1 -1*n#0 ; rule R1 1 1
obligation 3 ; hyp guard -1*n#0 1*q#2 ; goal -1*n#0 1*q#2 ; rule R1 1 1
obligation 4 ; goal 0 ; rule R1 1
cost min f n#0 | 2*mono$3$n#0$n#0 2*n#0 1 ; part 1 one ; part 2 iter 1 q#2 1 3 | 1*n#0 ; part 3 iter 2 k#1 1 2 | 1*n#0 ; total 3 4
```
A call: the clause of g is 3 * m + 1, so at 2 * n + 1 it is 6 * n + 4.
```accepted
obligation 1 ; hyp req 1*m#0 ; goal 1*m#0 ; rule R1 1 1
obligation 2 ; hyp inv 1*k#5 -1*m#0 ; goal 1*k#5 -1*m#0 ; rule R1 1 1
obligation 3 ; goal 0 ; rule R1 1
obligation 4 ; hyp req 1*n#0 ; goal 6*n#0 4 ; rule R1 1 1
cost min g m#0 | 3*m#0 1 ; part 1 one ; part 2 one ; part 3 seq 1 2 ; part 4 iter 3 k#5 1 2 | 1*m#0 ; total 4 3
cost min f n#0 | 6*n#0 5 ; part 1 one ; part 2 call g 3 4 | 2*n#0 1 | 6*n#0 4 ; part 3 seq 1 2 ; total 3 3
```
A call in a loop: the argument i is not closed; i >= 0 gives a value that is right for every iteration.
```accepted
obligation 1 ; goal 0 ; rule R1 1
obligation 2 ; hyp req 1*m#0 ; goal 1*m#0 ; rule R1 1 1
obligation 3 ; hyp inv 1*k#5 -1*m#0 ; goal 1*k#5 -1*m#0 ; rule R1 1 1
obligation 4 ; hyp inv 1*i#1 ; goal 1*i#1 ; rule R1 1 1
obligation 5 ; goal 1 ; rule R1 1
obligation 6 ; hyp req 1*n#0 ; goal 1*n#0 ; rule R1 1 1
obligation 7 ; hyp guard 1*k#2 -1*n#0 ; goal 1*k#2 -1*n#0 ; rule R1 1 1
cost min g m#0 | 1*m#0 1 ; part 1 zero ; part 2 iter 1 k#5 2 3 | 1*m#0 ; total 2 1
cost min f n#0 | 2*n#0 1 ; part 1 call g 4 5 | 1*i#1 | 1 ; part 2 iter 1 k#2 6 7 | 1*n#0 ; total 2 1
```
An upper and a lower block of one function, in both orders and with one name for V.
```accepted
obligation 1 ; goal 0 ; rule R1 1
cost f 0 | 1 ; part 1 one ; total 1 1
cost min f | 1 ; part 1 one ; total 1 1
```
```accepted
obligation 1 ; hyp req 1*n#0 ; goal 1*n#0 ; rule R1 1 1
obligation 2 ; hyp guard -1*k#5 1*n#0 -1 ; goal -1*k#5 1*n#0 -1 ; rule R1 1 1
obligation 3 ; hyp guard 1*k#5 -1*n#0 ; goal 1*k#5 -1*n#0 ; rule R1 1 1
obligation 4 ; goal 0 ; rule R1 1
cost min f n#0 | 1*n#0 1 ; part 1 zero ; part 2 iter 1 k#5 1 3 | 1*n#0 ; total 2 4
cost f 0 n#0 | 1*n#0 1 ; part 1 zero ; part 2 iter 1 k#5 1 2 | 1*n#0 ; total 2 4
```
A function with the name `min`: an upper block and a lower one.
```accepted
obligation 1 ; goal 0 ; rule R1 1
cost min 0 | 1 ; part 1 one ; total 1 1
cost min min | 1 ; part 1 one ; total 1 1
```
The clause max(n - 1, 0) + 1 with 1 <= n: it is n - min(n - 1, 0).
```accepted
min m 1*n#0 -1 | 0
obligation 1 ; hyp req 1*n#0 -1 ; goal 1*n#0 -1 ; rule R1 1 1
obligation 2 ; hyp guard 1*k#5 -1*n#0 1 ; goal 1*k#5 -1*n#0 1 ; rule R1 1 1
obligation 3 ; hyp req 1*n#0 -1 ; goal 1*m ; rule R17 min_eq_right 0 m
cost min f n#0 | -1*m 1*n#0 ; part 1 zero ; part 2 iter 1 k#5 1 2 | 1*n#0 -1 ; total 2 3
```

### 7.5 Refused

The clause is 1 too large: the goal is false, is not the form of the table, or has the direction of an upper block.
```refused
obligation 1 ; goal -1 ; rule R1 1
cost min f | 2 ; part 1 one ; total 1 1
```
```refused
obligation 1 ; goal 0 ; rule R1 1
cost min f | 2 ; part 1 one ; total 1 1
```
```refused
obligation 1 ; goal 1 ; rule R1 1
cost min f | 2 ; part 1 one ; total 1 1
```
An `alt` that takes the larger branch.
```refused
obligation 1 ; goal 0 ; rule R1 1
obligation 2 ; goal 1 ; rule R1 1
cost min f | 2 ; part 1 one ; part 2 one ; part 3 one ; part 4 seq 2 3 ; part 5 alt 1 4 2 1 | 2 ; total 5 1
```
```refused
obligation 1 ; goal 0 ; rule R1 1
obligation 2 ; goal 1 ; rule R1 1
cost min f | 2 ; part 1 one ; part 2 one ; part 3 one ; part 4 seq 2 3 ; part 5 alt 1 4 1 1 | 2 ; total 5 1
```
A branch that is not reached does not count: the goal of the `alt` rests on the state at the `if`.
```refused
obligation 1 ; hyp guard 1*n#0 -1 ; goal 1*n#0 -1 ; rule R1 1 1
obligation 2 ; goal 0 ; rule R1 1
cost min f n#0 | 1 ; part 1 zero ; part 2 zero ; part 3 alt 1 2 1 1 | -1*n#0 1 ; total 3 2
```
O2 of `iter`: the direction of an upper block; one iteration less than L; another name than V.
```refused
obligation 1 ; hyp req 1*n#0 ; goal 1*n#0 ; rule R1 1 1
obligation 2 ; hyp guard -1*k#5 1*n#0 -1 ; goal -1*k#5 1*n#0 -1 ; rule R1 1 1
obligation 3 ; goal 0 ; rule R1 1
cost min f n#0 | 1*n#0 1 ; part 1 zero ; part 2 iter 1 k#5 1 2 | 1*n#0 ; total 2 3
```
```refused
obligation 1 ; hyp req 1*n#0 ; goal 1*n#0 ; rule R1 1 1
obligation 2 ; hyp guard 1*k#5 -1*n#0 1 ; goal 1*k#5 -1*n#0 1 ; rule R1 1 1
obligation 3 ; goal 0 ; rule R1 1
cost min f n#0 | 1*n#0 1 ; part 1 zero ; part 2 iter 1 k#5 1 2 | 1*n#0 ; total 2 3
```
```refused
obligation 1 ; hyp req 1*n#0 ; goal 1*n#0 ; rule R1 1 1
obligation 2 ; hyp guard 1*i#5 -1*n#0 ; goal 1*i#5 -1*n#0 ; rule R1 1 1
obligation 3 ; goal 0 ; rule R1 1
cost min f n#0 | 1*n#0 1 ; part 1 zero ; part 2 iter 1 k#5 1 2 | 1*n#0 ; total 2 3
```
O1 of `iter` rests on the state at the loop, or on an `ens` hyp.
```refused
obligation 1 ; hyp guard 1*n#0 ; goal 1*n#0 ; rule R1 1 1
obligation 2 ; hyp guard 1*k#5 -1*n#0 ; goal 1*k#5 -1*n#0 ; rule R1 1 1
obligation 3 ; goal 0 ; rule R1 1
cost min f n#0 | 1*n#0 1 ; part 1 zero ; part 2 iter 1 k#5 1 2 | 1*n#0 ; total 2 3
```
```refused
obligation 1 ; hyp ens 1*n#0 ; goal 1*n#0 ; rule R1 1 1
obligation 2 ; hyp guard 1*k#5 -1*n#0 ; goal 1*k#5 -1*n#0 ; rule R1 1 1
obligation 3 ; goal 0 ; rule R1 1
cost min f n#0 | 1*n#0 1 ; part 1 zero ; part 2 iter 1 k#5 1 2 | 1*n#0 ; total 2 3
```
The `requires` allow n = 0 and the loop starts at 2: the number of iterations can be below 0.
```refused
obligation 1 ; hyp req 1*n#0 ; goal 1*n#0 -2 ; rule R1 1 1
obligation 2 ; hyp guard 1*k#5 -1*n#0 2 ; goal 1*k#5 -1*n#0 2 ; rule R1 1 1
obligation 3 ; goal 0 ; rule R1 1
cost min f n#0 | 1*n#0 -1 ; part 1 zero ; part 2 iter 1 k#5 1 2 | 1*n#0 -2 ; total 2 3
```
A form that is not closed: the bound of a loop, the clause.
```refused
obligation 1 ; hyp req 1*m#4 ; goal 1*m#4 ; rule R1 1 1
obligation 2 ; hyp guard 1*k#5 -1*m#4 ; goal 1*k#5 -1*m#4 ; rule R1 1 1
obligation 3 ; hyp req 1*m#4 ; goal 1*m#4 ; rule R1 1 1
cost min f n#0 | 1 ; part 1 zero ; part 2 iter 1 k#5 1 2 | 1*m#4 ; total 2 3
```
```refused
obligation 1 ; hyp req 1*x ; goal 1*x ; rule R1 1 1
cost min f n#0 | -1*x 1 ; part 1 one ; total 1 1
```
The total rests on a guard.
```refused
obligation 1 ; hyp guard 1*n#0 ; goal 1*n#0 ; rule R1 1 1
cost min f n#0 | -1*n#0 1 ; part 1 one ; total 1 1
```
A call in a lower block needs a lower block, one in an upper block an upper one.
```refused
obligation 1 ; goal 0 ; rule R1 1
obligation 2 ; goal 1 ; rule R1 1
cost g 0 | 1 ; part 1 one ; total 1 1
cost min f | 1 ; part 1 call g 1 2 | 1 ; total 1 1
```
```refused
obligation 1 ; goal 0 ; rule R1 1
obligation 2 ; goal 1 ; rule R1 1
cost min g | 1 ; part 1 one ; total 1 1
cost f 0 | 1 ; part 1 call g 1 2 | 1 ; total 1 1
```
A call: the value is more than the clause of g; the value is below 0; the number of arguments; G has a later block, or is F.
```refused
obligation 1 ; goal 0 ; rule R1 1
obligation 2 ; goal 2 ; rule R1 1
cost min g | 1 ; part 1 one ; total 1 1
cost min f | 2 ; part 1 call g 1 2 | 2 ; total 1 1
```
```refused
obligation 1 ; goal 0 ; rule R1 1
obligation 2 ; goal 2 ; rule R1 1
cost min g | -1 ; part 1 one ; total 1 2
cost min f | -1 ; part 1 call g 1 1 | -1 ; total 1 1
```
```refused
obligation 1 ; goal 0 ; rule R1 1
obligation 2 ; goal 1 ; rule R1 1
cost min g m#0 | 1 ; part 1 one ; total 1 1
cost min f | 1 ; part 1 call g 1 2 | 1 ; total 1 1
```
```refused
obligation 1 ; goal 0 ; rule R1 1
obligation 2 ; goal 1 ; rule R1 1
cost min f | 1 ; part 1 call g 1 2 | 1 ; total 1 1
cost min g | 1 ; part 1 one ; total 1 1
```
```refused
obligation 1 ; goal 0 ; rule R1 1
obligation 2 ; goal 1 ; rule R1 1
cost min f | 1 ; part 1 call f 1 2 | 1 ; total 1 1
```
A part that is not used, a part that is used twice, the last part is not the total.
```refused
obligation 1 ; goal 0 ; rule R1 1
cost min f | 1 ; part 1 one ; part 2 one ; total 2 1
```
```refused
obligation 1 ; goal 0 ; rule R1 1
cost min f | 3 ; part 1 one ; part 2 one ; part 3 seq 1 2 ; part 4 seq 1 3 ; total 4 1
```
```refused
obligation 1 ; goal 0 ; rule R1 1
cost min f | 1 ; part 1 one ; part 2 one ; part 3 seq 1 2 ; total 1 1
```
Two lower blocks about one function; an obligation of rule R4.
```refused
obligation 1 ; goal 0 ; rule R1 1
cost min f | 1 ; part 1 one ; total 1 1
cost min f | 1 ; part 1 one ; total 1 1
```
```refused
obligation 1 ; hyp req 1*n#0 ; hyp guard 1*v ; hyp guard -1*v 2 ; goal 1*n#0 ; rule R1 1 0 0 1
obligation 2 ; hyp req 1*n#0 ; goal 1*n#0 ; rule R4 v 3 1
cost min f n#0 | -1*n#0 1 ; part 1 one ; total 1 2
```

### 7.6 Malformed

```malformed
obligation 1 ; goal 0 ; rule R1 1
cost min | 1 ; part 1 one ; total 1 1
```
```malformed
obligation 1 ; goal 0 ; rule R1 1
cost min f 0 | 1 ; part 1 one ; total 1 1
```
```malformed
obligation 1 ; goal 0 ; rule R1 1
cost min f n#0 0 | 1 ; part 1 one ; total 1 1
```
```malformed
obligation 1 ; goal 0 ; rule R1 1
cost min f 1 ; part 1 one ; total 1 1
```
```malformed
obligation 1 ; goal 0 ; rule R1 1
costmin f | 1 ; part 1 one ; total 1 1
```
```malformed
obligation 1 ; goal 0 ; rule R1 1
cost min f n n | 1 ; part 1 one ; total 1 1
```
```malformed
ilog2 l 1*n
obligation 1 ; goal 0 ; rule R1 1
cost min f l | 1 ; part 1 one ; total 1 1
```
```malformed
obligation 1 ; goal 0 ; rule R1 1
cost min f | 1 ; part 1 one
```
The parts `loop` and `self`.
```malformed
obligation 1 ; goal 0 ; rule R1 1
cost min f | 1 ; part 1 zero ; part 2 loop 1 0 ; total 2 1
```
```malformed
obligation 1 ; goal 0 ; rule R1 1
cost min f | 0 ; part 1 self ; total 1 1
```
V is a parameter; two loops with one counter.
```malformed
obligation 1 ; hyp req 1*n#0 ; goal 1*n#0 ; rule R1 1 1
obligation 2 ; goal 0 ; rule R1 1
cost min f n#0 | 1*n#0 1 ; part 1 zero ; part 2 iter 1 n#0 1 2 | 1*n#0 ; total 2 2
```
```malformed
obligation 1 ; hyp req 1*n#0 ; goal 1*n#0 ; rule R1 1 1
obligation 2 ; hyp guard 1*k#5 -1*n#0 ; goal 1*k#5 -1*n#0 ; rule R1 1 1
obligation 3 ; goal 0 ; rule R1 1
cost min f n#0 | 2*n#0 2 ; part 1 zero ; part 2 iter 1 k#5 1 2 | 1*n#0 ; part 3 zero ; part 4 iter 3 k#5 1 2 | 1*n#0 ; part 5 seq 2 4 ; total 5 3
```
