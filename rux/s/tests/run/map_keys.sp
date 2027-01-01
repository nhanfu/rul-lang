# keys(m) and values(m) as lists: in the order the keys were added, a copy of the map's entries
use io
use strings

type Item = record
    name: text
    qty: int

function total(xs: list of int) -> int
    return sum x for x in xs

function names(m: map of text to int) -> list of text
    return keys(m)

main
    let m = map of text to int
    add 2 to m at "a"
    add 5 to m at "bb"
    let ks = keys(m)
    let vs = values(m)
    set m["a"] = 9
    add 1 to m at "c"
    io.print("{count(ks)} {count(vs)} {ks[0]} {vs[0]} {ks[1]} {total(vs)}")
    for each k in names(m)
        io.print(k)
    io.print("{sum v for v in values(m)} {"bb" in keys(m)} {count(keys(m))}")
    if any v in values(m): v > 8
        io.print("big")
    let stock = map of int to Item
    add Item("nut", 3) to stock at 7
    add Item("bolt", 4) to stock at 2
    let items = values(stock)
    set items[0].qty = 100
    io.print("{items[0].name} {items[0].qty} {stock[7].qty} {sum i.qty for i in values(stock)}")
    io.print("{total(keys(stock))}")
