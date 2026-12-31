# money: two-decimal literals are cents; + and -, the comparisons and printing with two decimals
use io

type Line = record
    price: money
    qty: int
    invariant price >= 0.00

function cost(q: int, unit: money) -> money
    let t = 0.00
    let i = 0
    while i < q
        increase i by 1
        increase t by unit
    return t

function sign(m: money) -> int
    if m < 0
        return 0 - 1
    if m == 0
        return 0
    return 1

main
    let price = 2.50
    let tax = 0.05
    let total = price + tax
    io.print("total {total}")
    io.print("diff {tax - price}")
    io.print("small {0.07} big {10.05} zero {0.00}")
    if total > price
        io.print("more than price")
    if tax >= 0.05
        io.print("tax ok")
    if total == 2.55
        io.print("equal")
    if total != price
        io.print("not equal")
    io.print("sign {sign(tax - price)} {sign(0.00)} {sign(total)}")
    let same = 0 + price
    io.print("same {same}")
    let bill = cost(3, 1.25)
    io.print("bill {bill} {cost(2, 0.10)}")
    set total = 0.00
    io.print("reset {total}")
    let l = Line(2.50, 3)
    if l.price > 1.00
        io.print("expensive")
    io.print("line {l.price} x{l.qty}")
    io.print("line cost {cost(l.qty, l.price)}")
    set l.price = l.price + 0.50
    io.print("raised {l.price}")
