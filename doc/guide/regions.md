# regions: all memory

There is no heap and there are no pointers. A region is a named array of a fixed size: `region r: i64 slot 1 len 64`.
Every index is proved to be inside it: guard it, mask it (`r[i & 63]`), or state it in `requires`.

A function takes a region as a parameter (`r: region i64`); a call that writes it says `mut`.

```rux
cap STDIO

region hist: i64 slot 1 len 16

fn bump(h: region i64, i: i64) -> i64 {
  if i >= 0 && i < len(h) {
    h[i] += 1
  }
  return 0
}

entry fn main() -> i64 {
  bump(mut hist, 3)
  bump(mut hist, 3)
  sys_exit(hist[3])
}
```
