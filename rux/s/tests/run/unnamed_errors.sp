# require and ensure with no else Name: the error is unnamed; a plain else takes it, and with none it
# passes to the caller
use io

type Account = record
    balance: int

function half(n: int) -> int raises Odd
    require n % 2 == 0
    return n / 2

action spend(acc: Account, amount: int)
    changes acc
    decrease acc.balance by amount
    ensure acc.balance >= 0

action spend_twice(acc: Account, amount: int)
    changes acc
    try spend(acc, amount)
    try spend(acc, amount)

main
    let a = Account(5)
    try spend_twice(a, 2)
    else
        io.print("no")
    try spend_twice(a, 1)
    else
        io.print("not enough")
    io.print("{a.balance}")
    let h = try half(6)
    else
        return 1
    io.print("{h}")
    let k = try half(3)
    else
        io.print("odd")
        return 2
    io.print("{k}")
