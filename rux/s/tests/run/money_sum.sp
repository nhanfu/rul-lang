use io

type R = record
    p: money
    q: int

function total(a: list of R) -> money
    return sum r.p for r in a

function show(m: money) -> money
    return m

action add_all(a: list of R, x: R)
    changes x
    set x.p = sum r.p for r in a

main
    let a = [R(1.00, 1), R(2.50, 2)]
    let s = sum r.p for r in a
    io.print("{s} {sum r.p for r in a}")
    let t = "t={sum r.p for r in a}"
    io.print(t)
    if s > 3.00
        io.print("big")
    if sum r.p for r in a > 3.00
        io.print("big2")
    io.print("{total(a)} {show(sum r.p for r in a)}")
    let u = 0.50 + sum r.p for r in a
    io.print("{u}")
    io.print("{sum r.q for r in a}")
    let x = R(0.00, 0)
    try add_all(a, x)
    io.print("{x.p}")
    set x.p = sum r.p for r in a
    io.print("{x.p}")
