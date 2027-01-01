use io

function big(a: int) -> bool
    return a > 3

main
    let x = big(5)
    let y = 2 > 1
    if x and y
        io.print("yes")
    let z = x == y
    let n = not z
    if z and not n
        io.print("same")
    let i = 0
    while x and i < 2
        increase i by 1
    io.print("{i} {x} {n}")
