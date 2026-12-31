# a construction that breaks its invariant stops the program with the line of the invariant
use io

type Range = record
    lo: int
    hi: int
    invariant lo <= hi

main
    let ok = Range(1, 2)
    io.print("first {ok.hi}")
    let bad = Range(5, 1)
    io.print("never {bad.lo}")
