use io

type Range = record
    lo: int
    hi: int
    invariant valid(lo)

function valid(x: int) -> bool
    return x >= 0

main
    io.print("x")
