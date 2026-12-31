# increase, decrease, remove, stop and skip: a skip in a for each moves on to the next item
use io

function first_above(xs: list of int max 6, limit: int) -> int
    let found = 0
    for each x in xs
        if x <= limit
            skip
        set found = x
        stop
    return found

function count_to(n: int) -> int
    let i = 0
    while true
        increase i by 1
        if i >= n
            stop
    return i

function sum_odd(n: int) -> int
    let s = 0
    let i = 0
    while i < n
        increase i by 1
        if i % 2 == 0
            skip
        increase s by i
    return s

main
    let xs = list of int max 6
    add 4 to xs
    add 7 to xs
    add 4 to xs
    add 9 to xs
    io.print("{first_above(xs, 5)} {first_above(xs, 9)} {count_to(4)} {sum_odd(6)}")
    remove 4 from xs
    let t = sum x for x in xs
    let c = 0
    for each x in xs
        set c = c + 1
    io.print("{c} {t}")
    remove 42 from xs
    remove 9 from xs
    let t2 = sum x for x in xs
    io.print("{t2}")
    let k = 10
    increase k by 5
    decrease k by 2 + 1
    io.print("{k}")
