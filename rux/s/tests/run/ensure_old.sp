# ensure and old: an ensure line of an action is tested on the new values before they are kept; a
# false one returns its else Name and writes nothing. old x is the value before the action began.
use io

type Account = record
    balance: int
    limit: int

action charge(acc: Account, amount: int) -> int
    changes acc
    reject Empty if amount <= 0
    increase acc.balance by amount
    ensure acc.balance <= old acc.balance + acc.limit else TooMuch
    return acc.balance

action top_up(acc: Account, amount: int)
    changes acc
    increase acc.balance by amount
    ensure acc.balance <= 100 else Capped

main
    let a = Account(10, 20)
    try charge(a, 15)
    else TooMuch
        io.print("too much")
    io.print("{a.balance} {a.limit}")
    try charge(a, 40)
    else TooMuch
        io.print("too much")
    io.print("{a.balance} {a.limit}")
    try charge(a, 0)
    else Empty
        io.print("empty")
    io.print("{a.balance}")
    try top_up(a, 70)
    else Capped
        io.print("capped")
    io.print("{a.balance}")
    try top_up(a, 6)
    else Capped
        io.print("capped")
    io.print("{a.balance}")
