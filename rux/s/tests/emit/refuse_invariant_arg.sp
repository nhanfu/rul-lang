use io

type Range = record
    lo: int
    hi: int
    invariant lo <= hi

function width(r: Range) -> int
    return r.hi - r.lo

main
    let w = width(Range(1, 2))
    io.print("{w}")
