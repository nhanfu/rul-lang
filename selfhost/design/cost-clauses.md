# Ghost functions and cost clauses in the language

The source level of Part B of `crosskernel-and-cost.md`. The certificate level is `cost-format.md`.

## 1. Ghost functions

`math::min(a, b)`, `math::max(a, b)`, `math::ilog2(n)` and `math::pow2(k)` may stand in `requires`, `ensures`, `invariant`, `cost` and `iterations`. A body does not call them. A clause
with one of them compares i64 values only, is not in the compiled program, and needs a proved program: `--shared`, `--no-kernel`, `--dev` and `--allow-unverified` do not build it.
A function of the program with one of these names (for example from `use math.math`) keeps its meaning: the name is then that function, and the proof refuses it in a contract.
No law speaks about `ilog2(n)` for n <= 0 and about `pow2(k)` for k < 0.

## 2. The clause `cost E`

At most one, among `requires` and `ensures`, on an ordinary `fn` with a body. E is an i64 expression with + - *, over the parameters, constants with a literal value, integers and ghost functions. It uses
the values of the parameters at entry. Claim: a run that starts with the `requires` true takes at most E steps.

## 3. Steps

| Text | Steps |
|---|---|
| `let`, `var`, assignment, compound assignment, a call as a statement, `return` | 1, plus the calls inside |
| `break`, `continue`, `break if C`, `continue if C` | 1, plus the calls in C |
| `if C { A } else { B }` | 1, plus the calls in C, plus the larger of A and B (0 without `else`). `else if` is an `if` in the `else` branch |
| `switch X { L1 => { A } ... else => { B } }` | 1, plus the calls in X, plus the largest arm (0 when no arm runs). The names in `Case(a, b)` are not statements: 0 |
| `while C @bound(N) { A }` | the calls in C, plus 1, plus N * (the calls in C, plus A, plus 1) |
| `while C @bound(N) iterations K <= E ... { A }` | the same with E in place of N |
| `loop @bound(N) { A }`, with or without `iterations` | 1 + N * (A + 1), or 1 + E * (A + 1). The iteration that ends by `break` counts as one |
| a call `g(X, ...)` | the clause of g at the values of the arguments, plus the calls in the arguments |
| a call in the index of a compound assignment, `t[g(X)] += 1` | counted once; it runs once |
| `len(R)`, `i64(X)` and the other number conversions | 0, plus the calls inside |
| the calls in `requires`, `ensures`, `invariant`, and the clauses | 0 |

Every statement of a block counts, also one after a `return`. So the statements after an `if` that returns are counted for both branches: the clause is safe, and it can be larger than
every run (`selfhost/cost/branch/ok_early_return.rux`: 8, and no run takes more than 6). `&&` and `||` evaluate both sides.

## 4. The clause `iterations K <= E`

After `@bound(N)`, before `invariant`. K is a new name: the number of completed iterations, 0 at the first test. It may stand in the invariant of this loop and in the clauses of the
loops inside it. A clause with K is ghost. E is an expression as in section 2, over the parameters and over variables that the loop does not change.
To prove: E >= 0 from the `requires`; and K + 1 <= E at the start of the body.

When E is not over the parameters, for example `while j < i ... iterations q <= i` inside a loop over i, a bound M over the parameters takes the place of E, for the steps too.
The generator takes M from the facts it knows there (`i < n` gives `n - 1`), and the kernel proves q + 1 <= M and M >= 0. So a triangle of loops costs the full rectangle of its
largest inner loop, and `requires 0 <= n` is not enough for `n - 1`: write `requires 1 <= n`, or `iterations q <= n`.

A loop that halves a value can have a logarithmic bound. The invariant states the product with `pow2(k)`, and the generator finds the steps:

```
fn search(key: i64, n: i64) -> i64
  requires 1 <= n && n <= 64
  cost 4 * math::ilog2(n) + 8
...
  while lo < hi @bound(20) iterations k <= math::ilog2(n) + 1 invariant 0 <= lo && lo <= hi && hi <= n && (hi - lo) * math::pow2(k) <= n {
```

The arms of an `if` at the end of the body may assign the same variable. `ilog2(0)` has no value, so the function needs `requires 1 <= n`, or the clauses use `math::ilog2(math::max(n, 1))`.
With `continue` in place of `else` the clause is `6 * math::ilog2(n) + 10`: the statement after the `if` is counted for both arms. Examples: `selfhost/cost/log/ok_*.rux`.

## 5. Refused in a function with `cost`

`new`, `grow`, `free`, `drop`, `sys_*`, threads, channels, coroutines, foreign functions, a call through a function table, a loop without `@bound`, records and struct values,
a called function without `cost`, a circle of calls between two functions, more than one call to itself on a path or one in a loop, a call to itself without `@depth(N)`, an `if` that gives a value.

With `@depth(N)`: the clause is at least N times the steps of the body without the call to itself, and these steps are a constant. N is the number of frames that `@depth` allows:
a run with more frames ends with exit code 78, and the claim is about the steps until then.

## 6. The clause `cost_min E`

At most one, beside or without `cost`, with E as in section 2. Claim: a run that starts with the `requires` true **and returns** takes at least E steps. A run that ends with a trap, a failed
contract or `sys_exit` is not meant. The certificate is section 7 of `cost-format.md`.

| Text | Lower count |
|---|---|
| a statement | 1, plus the lower counts of the calls in it |
| `if`, `switch` | 1, plus the calls in the condition, plus the **smallest** branch (0 without `else`) |
| `while i < n @bound(N) { A }` that starts with i = c | the calls in the condition, plus 1, plus (n - c) * (the calls in the condition, plus A, plus 1) |
| a call `g(X, ...)` | the `cost_min` of g at the values of the arguments, or 0 when g has none, plus the calls in the arguments |

The loop has no `iterations` clause for this: the generator counts by itself. It asks that

- the test is `i < n`, i is a variable with a constant value c before the loop, and n is a parameter, a constant, a number or a variable;
- the body adds 1 to i once, as a statement of its own at the top of the body, and changes neither i nor n elsewhere;
- the `requires` give c <= n, and n - c fits `@bound(N)`. Without the second, every run could trap, and the claim would say nothing.

Refused in a function with `cost_min`: every other loop, `break`, `continue`, a `return` that is not the last statement on its path, a call to itself, and what section 5 refuses (a missing
`cost_min` of a called function is allowed). When n is not over the parameters, the generator takes a lower bound over the parameters from the facts it knows there.

```
fn sum(n: i64) -> i64
  requires 0 <= n && n <= 1000
  cost_min 3 * n + 4
{
  var s = 0
  var i = 0
  while i < n @bound(1000) {
    s += a[i]
    i += 1
  }
  return s
}
```

Examples: `selfhost/cost/min/`, `selfhost/cost/sort/ok_bubble_min.rux`, `selfhost/cost/sort/ok_counting_min.rux`.

## 7. Not supported

- A clause with a product inside `math::min` or `math::max` may be refused with the place `head`, also when it is right: the generator does not write the line of that product. This holds
  for `cost` and `cost_min`, and is older than `cost_min`. In 600 random programs 68 right `cost_min` clauses were refused, for this reason or because no proof was found.

- A right clause may be refused: the generator tries a fixed order of cases for `math::max`. In 400 random programs with three nested loops about 6 of 100 right clauses are refused.
  A clause that is too small is never accepted.
