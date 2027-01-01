use io

type Item = record
    name: text max 5
    qty: int check value >= 0
    price: money check value > 0

type Shelf = record
    items: list of Item max 4

action put(s: Shelf, name: text, qty: int)
    changes s.items
    add Item(name, qty, 1.50) to s.items

action take(s: Shelf, i: int)
    changes s.items
    decrease s.items[i].qty by 1

main
    let s = Shelf(list of Item max 4)
    try put(s, "bolt", 2)
    try put(s, "washers", 2)
    else Full
        io.print("name too long")
    let i = Item("nut", 1, 0.25)
    set i.qty = 5
    io.print("{i.qty} {count(s.items)}")
    try take(s, 0)
    try take(s, 0)
    io.print("{s.items[0].qty}")
    try take(s, 0)
    io.print("unreachable")
