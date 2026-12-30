# csv: a streaming CSV reader and writer helpers

A package (`package.toml`, no capability), RFC 4180, learn-from-blood L. The API is in the header of `csv.rux`.

The reader takes one byte and says what it meant (part of the field, end of field, end of row, error), so no size
of input, row or field is fixed in the package. The delimiter is any byte but a quote, CR and LF. A CR, a LF and a
CR LF each end a row; an empty line is a row of one empty field (Python's `csv` gives an empty row there).

`sh rux/check_libs.sh csv` runs the tests of `tests/` with `rul test`: hand cases, random tables written with the
writer helpers and read back, readings of random bytes that a second reading of the rules (in Python) gave once, and
one `@proved` test that has the proof kernel accept the package.

## Not done

Headers and types of columns, comments, a BOM.
