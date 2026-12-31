# records: construction, field access and set, a copy on assignment, a record passed and returned
use io

type Point = record
    x: int
    y: int

type Seg = record
    id: int
    a: Point
    b: Point

function dist2(p: Point) -> int
    return p.x * p.x + p.y * p.y

function far(s: Seg) -> Point
    if dist2(s.a) > dist2(s.b)
        return s.a
    return s.b

function moved(p: Point, dx: int) -> Point
    return Point(p.x + dx, p.y)

main
    let p = Point(3, 4)
    let s = Seg(1, p, Point(6, 8))
    let q = p
    set q.x = 30
    io.print("{p.x} {q.x} {dist2(p)} {dist2(s.b)}")
    io.print("{s.id} {s.b.y} {far(s).x} {moved(s.a, 10).x}")
    let m = moved(q, 1)
    io.print("{m.x} {m.y} {p.x}")
