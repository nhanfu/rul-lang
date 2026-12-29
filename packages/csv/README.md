# csv: a streaming CSV reader and writer helpers

A package (`package.toml`, no capability), RFC 4180, learn-from-blood L. The API is in the header of `csv.rux`.

The reader takes one byte and says what it meant (part of the field, end of field, end of row, error), so no size
of input, row or field is fixed in the package. The delimiter is any byte but a quote, CR and LF. A CR, a LF and a
CR LF each end a row; an empty line is a row of one empty field (Python's `csv` gives an empty row there).

`sh rux/check_libs.sh csv` builds `tests/drive.rux` with the proof and compares it with Python's `csv` on random
tables and with a second reading of the rules on random bytes.

## Not done

Headers and types of columns, comments, a BOM.
