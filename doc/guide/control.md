# control: if, loops, switch, enum

Every loop has a bound that the compiler proves or checks: `@bound(N)`. A loop without one needs `cap DIVERGE`.
`break if c` and `continue if c` leave a loop.

```rux
cap STDIO

enum Kind { digit, letter, other }

fn kind(c: i64) -> i64 {
  if c >= 48 && c <= 57 {
    return Kind.digit
  }
  if c >= 97 && c <= 122 {
    return Kind.letter
  }
  return Kind.other
}

entry fn main() -> i64 {
  var i = 40
  var digits = 0
  while i < 80 @bound(40) {
    switch kind(i) {
      Kind.digit => {
        digits += 1
      }
      else => {}
    }
    i += 1
  }
  sys_exit(digits)
}
```
