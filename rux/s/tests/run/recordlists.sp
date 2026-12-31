# lists of records (a struct of arrays): add, for each that updates an item in place, sum, a copy
# that does not change the original, a list as a parameter, a result and a record field
use io

type Line = record
    qty: int
    ok: bool

type Order = record
    lines: list of Line max 4
    total: int

function count_ok(xs: list of Line max 4) -> int
    let n = 0
    for each l in xs where l.ok == true
        set n = n + 1
    return n

function bump(xs: list of Line max 4) -> list of Line max 4
    let out = xs
    for each l in out
        set l.qty = l.qty + 1
    return out

main
    let o = Order(list of Line max 4, 0)
    add Line(2, true) to o.lines
    add Line(5, false) to o.lines
    for each l in o.lines
        set l.qty = l.qty * 10
    let t = sum l.qty for l in o.lines
    set o.total = t
    io.print("{o.total} {count_ok(o.lines)}")
    let b = bump(o.lines)
    let tb = sum l.qty for l in b
    let ta = sum l.qty for l in o.lines
    io.print("{tb} {ta}")
    let c = o.lines
    for each l in c
        set l.qty = 0
    let tc = sum l.qty for l in c
    let tz = sum l.qty for l in o.lines
    io.print("{tc} {o.total} {tz}")
    let big = list of Line max 4
    for each l in o.lines where l.qty > 30
        add l to big
    let tg = sum l.qty for l in big
    io.print("{count_ok(big)} {tg}")
