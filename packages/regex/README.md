# regex: regular expressions with a proved bound on the work

A package (`package.toml`, no capability), learn-from-blood L. The syntax and the API are in the header of
`regex.rux`.

The pattern becomes a Thompson NFA and all its states run over the text at once: no backtracking, at most one visit
per state and byte, whatever the pattern. Every loop has a fixed bound and every index is proved. A pattern is at
most 255 bytes and 1024 states; a bigger one is refused with a code.

`sh rux/check_libs.sh regex` runs the tests of `tests/` with `rul test`: hand cases, random patterns with the answers
that Python's `re` gave once, and one `@proved` test that has the proof kernel accept the package.

## Not done

Captures, `{m,n}`, lazy quantifiers, UTF-8 classes (the classes are of bytes), the start of a match.
