# proofs: requires, ensures, types with a condition

The proof kernel checks every contract when the program is built; nothing is checked at run time.

- `requires E` before the body: each call site proves it. `ensures E` uses `result`.
- `invariant E` after `@bound(N)` on a loop.
- `type Month = i64 where self >= 1 && self <= 12`: a parameter, result or `let` of this type carries the condition.
- Data from outside is checked with an `if` before the call; inside the `if` the condition is known.
- `cost E` bounds the number of steps of a function.
- `?name: i64` (or `u8`, `bool`, `f64`) is a typed hole: the build is refused, the message names what is in scope, and
  the refusals of the kernel before it say what the value must satisfy.

```rux
cap STDIO

type Month = i64 where self >= 1 && self <= 12

region days: i64 slot 1 len 13

fn length(m: Month) -> i64 {
  return days[m]
}

fn at(i: i64) -> i64
  requires 0 <= i && i < 13
{
  return days[i]
}

entry fn main() -> i64 {
  days[2] = 28
  var m = 2
  if m >= 1 && m <= 12 {
    sys_exit(length(m) + at(m))
  }
  sys_exit(1)
}
```
