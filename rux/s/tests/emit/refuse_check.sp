use io

type Point = record
    x: int
    y: int check x >= 0

main
    let p = Point(1, 2)
    io.print("{p.x}")
