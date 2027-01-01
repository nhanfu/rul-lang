use io

type P = record
    x: int
    name: text
    tags: list of int max 4

type B = record
    p: P
    n: int

type Q = record
    x: int
    name: text

type V = A(x: int) | C(t: text)

main
    let a = P(1, "a", [1])
    let b = B(P(0, "z", list of int max 4), 5)
    set b.p = a
    set a = P(2, "b", [7, 8])
    io.print("{b.p.x} {b.p.name} {count(b.p.tags)} {a.x} {a.name} {a.tags[1]}")
    let v = A(3)
    set v = C("hi")
    match v
        case A(x)
            io.print("{x}")
        case C(t)
            io.print(t)
    let xs = [1, 2, 3]
    set xs = [4]
    io.print("{count(xs)} {xs[0]}")
    let ys = [9, 9]
    set ys = xs
    io.print("{count(ys)} {ys[0]}")
    let m = map of int to Q
    add Q(1, "q") to m at 1
    set m[1] = Q(3, "c")
    io.print("{m[1].x} {m[1].name}")
