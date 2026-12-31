# variants: constructors, a variant as a parameter, a result and a local, and match with names
use io

type Shape = Circle(r: int) | Square(side: int) | Dot

type Holder = record
    s: Shape
    n: int

function area(s: Shape) -> int
    match s
        case Circle(r)
            return 3 * r * r
        case Square(side)
            return side * side
        case Dot
            return 0
    return 0 - 1

function grow(s: Shape, k: int) -> Shape
    match s
        case Circle(r)
            return Circle(r + k)
        case Square(side)
            return Square(side + k)
        case Dot
            return s
    return Dot

main
    let s = Circle(2)
    let q = Square(3)
    let d = Dot
    io.print("{area(s)} {area(q)} {area(d)}")
    let g = grow(q, 1)
    io.print("{area(g)} {area(grow(d, 5))}")
    match g
        case Square(side)
            io.print("square {side}")
        case Circle(r)
            io.print("circle {r}")
    let h = Holder(Circle(4), 1)
    match h.s
        case Circle(r)
            io.print("h {r}")
        case Dot
            io.print("hd")
