# return in an action with -> type, and let NAME = try call with its else blocks: an int and a
# record result, a reject path (the value is then zero), a return inside an else block, and an
# error with no block that goes on to the caller
use io

type Account = record
    balance: int
    log: int

type Pair = record
    lo: int
    hi: int

type Quote = record
    price: int
    fee: Pair

action withdraw(acc: Account, amount: int) -> int
    changes acc
    reject Short if acc.balance < amount
    decrease acc.balance by amount
    increase acc.log by 1
    return acc.balance

action quote(q: int) -> Quote
    reject Bad if q < 0
    return Quote(q * 2, Pair(q, q + 1))

action twice(acc: Account, amount: int) -> int
    changes acc
    let left = try withdraw(acc, amount)
    else Short
        return 0 - 1
    let again = try withdraw(acc, left)
    else Short
        return 0 - 2
    return again

action price_of(q: int) -> int
    let quoted = try quote(q)
    if quoted.price > 100
        return 100
    return quoted.price

action show_twice(acc: Account, amount: int) -> int
    changes acc
    let tw = try twice(acc, amount)
    io.print("twice {tw} {acc.balance} {acc.log}")
    return tw

action show_price(q: int) -> int
    let p = try price_of(q)
    else Bad
        io.print("bad price")
        return 0 - 4
    io.print("price {p}")
    return p

action show_quote(q: int) -> int
    let qu = try quote(q)
    io.print("quote {qu.price} {qu.fee.lo} {qu.fee.hi}")
    return qu.fee.hi

function safe_price(q: int) -> int
    let p = try price_of(q)
    else Bad
        return 0 - 9
    return p + 1

main
    let a = Account(100, 0)
    let b = Account(5, 0)
    try show_twice(a, 20)
    else Short
        io.print("no")
    io.print("a {a.balance} {a.log}")
    try show_twice(b, 9)
    else Short
        io.print("no")
    io.print("b {b.balance} {b.log}")
    try show_price(5)
    else Bad
        io.print("no")
    try show_price(0 - 1)
    else Bad
        io.print("no")
    try show_price(80)
    else Bad
        io.print("no")
    try show_quote(4)
    else Bad
        io.print("no")
    try show_quote(0 - 4)
    else Bad
        io.print("quote bad")
    io.print("safe {safe_price(5)} {safe_price(0 - 1)}")
