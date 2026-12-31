# actions: reject before the writes (all or nothing), try with else Name blocks, a plain else, and
# an error that goes on to the enclosing action
use io

type Account = record
    balance: int
    log: int

action withdraw(acc: Account, amount: int)
    changes acc
    reject Empty if amount <= 0
    reject Short if acc.balance < amount
    decrease acc.balance by amount
    increase acc.log by 1

action transfer(from: Account, to: Account, amount: int)
    changes from, to
    try withdraw(from, amount)
    increase to.balance by amount

function show(a: Account) -> int
    return a.balance * 10 + a.log

main
    let a = Account(100, 0)
    let b = Account(5, 0)
    try withdraw(a, 30)
    else Empty
        io.print("empty")
    io.print("{show(a)}")
    try withdraw(a, 0)
    else Empty
        io.print("empty")
    else
        io.print("other")
    io.print("{show(a)}")
    try withdraw(b, 9)
    else Short
        io.print("short {show(b)}")
    try transfer(a, b, 20)
    else Short
        io.print("no")
    io.print("{show(a)} {show(b)}")
    try transfer(b, a, 500)
    else Short
        io.print("refused")
    io.print("{show(a)} {show(b)}")
