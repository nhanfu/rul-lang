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
| `ilog2 NAME LIN` | NAME is the largest k with 2^k <= LIN, when LIN >= 1. For LIN <= 0 NAME is some integer about which no rule says anything |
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
