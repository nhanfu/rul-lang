use io
use strings

function half(a: int, b: int) -> bool
    return b != 0 and a / b > 1

main
    let t = "ab c"
    let i = 0
    while i < strings.length(t) and strings.char_at(t, i) != " "
        increase i by 1
    io.print("word ends at {i}")
    let n = 0
    if n == 0 or 10 / n > 1
        io.print("or short")
    if half(9, 0)
        io.print("bad")
    else
        io.print("and short")
    while true
        increase n by 1
        if n > 3
            stop
    let k = 0
    while count(strings.split(t, " ")) > k
        increase k by 1
    io.print("{n} {k}")
    return 3
