use io

type Point = record
    x: int
    y: int

main
    let p = Point(1, 2)
    io.print("{p.z}")
