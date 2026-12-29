# test: tests beside the code

A `test "name" { .. }` block is run by `rul test FILE_OR_FOLDER`; a normal build ignores it. Use `expect(c)` and
`expect_eq(a, b)`: a failed one ends that test with its line and values, and the others still run.

```rux
fn double(x: i64) -> i64 {
  return x * 2
}

test "double" {
  expect_eq(double(21), 42)
  expect(double(0) == 0)
}
```
