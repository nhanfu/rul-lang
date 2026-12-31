# an action whose write breaks the invariant: the caller's try checks the record and stops with the
# line of the invariant
use io

type Range = record
    lo: int
    hi: int
    invariant lo <= hi

action raise_lo(r: Range, by: int)
    changes r
    increase r.lo by by

main
    let r = Range(1, 5)
    try raise_lo(r, 3)
    io.print("lo {r.lo}")
    try raise_lo(r, 9)
    io.print("never {r.lo}")
