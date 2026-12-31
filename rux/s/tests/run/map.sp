# maps of int keys: add ... at (a new key is appended, an old one is changed), m[k] reads it,
# set, increase and decrease write it, k in m, count(m), a map of bools filled in a while loop,
# and a loop that tests the keys of one map against the other's count
use io

main
    let stock = map of int to int
    add 10 to stock at 7
    add 20 to stock at 3
    add 30 to stock at 7
    io.print("{stock[7]} {stock[3]} {count(stock)}")
    if 3 in stock
        io.print("yes")
    increase stock[3] by 5
    decrease stock[7] by 1
    set stock[3] = stock[3] * 2
    io.print("{stock[3]} {stock[7]}")
    let flag = 0
    if not (4 in stock)
        set flag = 1
    io.print("{flag}")
    let seen = map of int to bool
    let i = 0
    while i < 5
        add true to seen at i * i
        set i = i + 1
    io.print("{count(seen)} {count(stock)}")
    let total = 0
    let j = 0
    while j < 5
        if j in seen
            set total = total + 1
        set j = j + 1
    io.print("{total}")
