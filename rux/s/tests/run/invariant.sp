# record invariants: checked after a construction (a let, here count(items) of a list) and after an
# action's writes are committed (the caller's try); an action may break an invariant between its own
# writes (shift does, and the invariant holds again at the end)
use io

type Range = record
    lo: int
    hi: int
    invariant lo <= hi

type Bag = record
    n: int
    items: list of int
    invariant n == count(items)

action widen(r: Range, by: int)
    changes r
    reject Negative if by < 0
    increase r.hi by by

action shift(r: Range, by: int)
    changes r
    increase r.lo by by
    increase r.hi by by

main
    let r = Range(1, 5)
    io.print("range {r.lo} {r.hi}")
    try widen(r, 3)
    else Negative
        io.print("negative")
    io.print("range {r.lo} {r.hi}")
    try widen(r, 0 - 1)
    else Negative
        io.print("negative")
    try shift(r, 10)
    io.print("shifted {r.lo} {r.hi}")
    let b = Bag(0, list of int max 8)
    io.print("bag {b.n}")
    let w = Range(2, 9)
    io.print("made {w.lo} {w.hi}")
