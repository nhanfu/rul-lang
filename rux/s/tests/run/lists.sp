# lists: add, for each with where, sum, a list as a parameter, a result and a record field
use io

type Bag = record
    items: list of int max 8
    total: int

function squares(n: int) -> list of int max 8
    let xs = list of int max 8
    let i = 1
    while i <= n
        add i * i to xs
        set i = i + 1
    return xs

function count_of(xs: list of int max 8) -> int
    let n = 0
    for each x in xs
        set n = n + 1
    return n

function count_big(xs: list of int max 8, limit: int) -> int
    let n = 0
    for each x in xs where x > limit
        set n = n + 1
    return n

function total_of(xs: list of int max 8) -> int
    return sum x for x in xs

main
    let sq = squares(5)
    io.print("{count_of(sq)} {total_of(sq)} {count_big(sq, 5)}")
    let free = list of int
    add 7 to free
    add 9 to free
    let t = sum x for x in free
    let c = 0
    for each x in free
        set c = c + 1
    io.print("{c} {t}")
    let bag = Bag(list of int max 8, 3)
    add 2 to bag.items
    io.print("{count_of(bag.items)} {bag.total} {total_of(sq) + bag.total}")
