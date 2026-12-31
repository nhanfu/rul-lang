use io

type Point = record
    x: int
    y: int

main
    let p = Point(1, 2)
    let q = Point(3, 4)
    set p = q
    io.print("{p.x}")
