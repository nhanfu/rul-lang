# sums and list arguments in conditions, returns and loops; a record result read by field
use io

type Pair = record
    lo: int
    hi: int

function build(n: int) -> list of int max 6
    let xs = list of int max 6
    let i = 1
    while i <= n
        add i to xs
        set i = i + 1
    return xs

function total(xs: list of int max 6) -> int
    return sum x for x in xs

function span(xs: list of int max 6) -> Pair
    let lo = 1000
    let hi = 0
    for each x in xs
        if x < lo
            set lo = x
        if x > hi
            set hi = x
    return Pair(lo, hi)

function above(xs: list of int max 6, t: int) -> int
    let n = 0
    for each x in xs where total(build(x)) > t
        set n = n + 1
    return n

main
    let xs = build(4)
    if total(xs) > 9
        io.print("big {total(xs)}")
    let p = span(build(5))
    io.print("{p.lo} {p.hi} {span(xs).hi - span(xs).lo}")
    io.print("{above(xs, 3)} {above(build(3), 0)}")
