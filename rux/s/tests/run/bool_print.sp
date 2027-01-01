use io
type F = record
    ok: bool
type E = X | Y
const C = Y
function even(n: int) -> bool
    return n % 2 == 0
function show(b: bool) -> int
    io.print("{b}")
    return 0
main
    let f = F(true)
    let xs = [true, false]
    let m = map of int to bool
    add even(3) to m at 1
    let y = even(2)
    io.print("{f.ok} {xs[1]} {m[1]} {y} {not y} {1 > 0} {C} {any x in xs: x}")
    let s = "is {y}"
    io.print(s)
    let z = show(even(4))
