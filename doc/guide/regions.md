# regions: all memory

There is no heap and there are no pointers. A region is a named array of a fixed size: `arena r: i64 slot 1 len 64`.
Every index is proved to be inside it: guard it, mask it (`r[i & 63]`), or state it in `requires`.

A function takes a region as a parameter (`r: arena i64`); a call that writes it says `mut`.

```rux
cap STDIO

arena hist: i64 slot 1 len 16

fn bump(h: arena i64, i: i64) -> i64 {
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

`sha256_try(h, r, at)` hashes the block `r[at .. at+64)` into the eight words of the `i64` arena `h` with the CPU's SHA
instructions and gives 1, or gives 0 with `h` unchanged on a CPU without them: write the plain rounds for that case.
`load_le32(r, i)`, `load_le64`, `load_be32`, `store_le32(r, i, v)` and `store_le64` move 4 or 8 bytes of a `u8` arena
at once; the index is proved like any other.
`load_u32x4(r, i)`, `store_u32x4(r, i, v)`, `wrapping_add(v, w)`, `v ^ w` and `rotr32x4(v, n)` work on four 32 bit
lanes at once (`u32x4`, SSE2, 16 bytes of a `u8` arena). Such a value lives in a `let` or `var` of the function that
made it: it is no parameter, result, field or element.
