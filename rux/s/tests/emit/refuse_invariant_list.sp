use io

type Range = record
    lo: int
    hi: int
    invariant lo <= hi

type Shelf = record
    ranges: list of Range max 4

main
    io.print("x")
