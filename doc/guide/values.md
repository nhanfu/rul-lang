# values: types and operators

`i64`, `u8`, `f64`, `bool`; `i8 i16 i32 u16 u32 u64 usize isize` are 64-bit values whose range is proved.
An arena element may be any integer type (`arena r: i32 slot 1 len 8`, also as a parameter `r: arena i32`); a cell of
a sized type takes 8 bytes, and `r[i] += v` is not supported on it (write `r[i] = r[i] + v`). Record fields, channel
elements and generic type arguments take no sized type.
`let x = e` cannot change, `var x = e` can. A function takes at most 4 parameters that are not regions.

- Conversions are calls: `u8(x)`, `i64(x)`, `f64(x)`. `u8(x)` needs a proof that x is in 0..255; `truncate_u8(x)` keeps
  the low byte on purpose.
- `>>` is unsigned. `&&` and `||` evaluate BOTH sides: a guard in the left side does not protect the right one, so
  nest the `if`s.
- `i64` arithmetic wraps.

```rux
cap STDIO

const LIMIT = 100

fn clamp(v: i64) -> i64 {
  var r = v
  if r > LIMIT {
    r = LIMIT
  }
  if r < 0 {
    r = 0
  }
  return r
}

entry fn main() -> i64 {
  sys_exit(clamp(250) - 58)
}
```
