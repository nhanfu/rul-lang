# decimal: exact fixed-point decimals

A package (`package.toml`, no capability) for money and other values that must not be rounded by accident
(learn-from-blood L). Its API is in the header of `decimal.rux`.

- A value is an `i64` count of units at a scale the program chooses (0..18 digits after the point).
- `decimal::NONE` is "no value": a bad input, a result that does not fit and a division by zero give it, and every
  operation passes it on. Nothing traps.
- `mul`, `div` and `muldiv` keep the whole 128-bit product, then round: DOWN, HALF_UP, HALF_EVEN, FLOOR or CEIL.
- Text goes in one byte at a time (`parse_start`, `parse_byte`, `parse_end`) and comes out of `fmt` and `fmt_at`,
  because a package function cannot take a region of the program.

`sh rux/check_libs.sh decimal` runs the tests of `tests/` with `rul test`: hand cases, tables of vectors that
Python's integers gave once, every small quotient in every rounding mode, and one `@proved` test that has the proof
kernel accept the package.

## Not done

A value and its scale in one word, scales above 18, decimal128, locale formats.
