use io

type Range = record
    lo: int
    hi: int
    invariant lo <= hi

type Shelf = record
    id: int
    r: Range

main
    io.print("x")
