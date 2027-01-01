use io
use strings

const NAME = "zed"
const STEP = 2.50

type Point = record
    x: int
    y: int

type Bag = record
    items: list of int max 8
    names: list of text max 4
    n: int

function total(b: Bag) -> int
    return sum v for v in b.items

function grow(b: Bag, k: int) -> Bag
    let d = b
    set d.items[0] = k
    add k to d.items
    return d

action push(b: Bag, v: int)
    changes b.items, b.n
    add v to b.items
    increase b.n by 1

main
    let xs = [3, 1, 4]
    set xs[1] = 10
    increase xs[2] by 5
    io.print("{xs[0]} {xs[1]} {xs[2]} {count(xs)}")
    let ps = [Point(1, 2), Point(3, 4)]
    set ps[0].y = 9
    let p = ps[0]
    io.print("{p.x} {p.y} {ps[1].x}")
    let words = strings.split("one two three", " ")
    let rest = words.from(1)
    io.print("{words[0]} {rest[0]} {count(rest)}")
    for each w in rest
        io.print(w)
    if words[0] == "one" and "hre" in words[2]
        io.print("found")
    if any x in xs: x > 9
        io.print("any")
    if all q in ps: q.x > 0 and q.y > 0
        io.print("all")
    if not all q in ps: q.x > 1
        io.print("not all")
    let b = Bag([1, 2], list of text, 0)
    add NAME to b.names
    let c = grow(b, 7)
    io.print("{total(b)} {total(c)} {b.items[0]} {c.items[0]} {c.names[0]}")
    try push(c, 5)
    io.print("{total(c)} {c.n} {count(c.items)}")
    let price = STEP * 3
    io.print("{price} {NAME}")
    let empty = []
    add Point(5, 6) to empty
    io.print("{empty[0].y}")
    io.print("{xs[3]}")
