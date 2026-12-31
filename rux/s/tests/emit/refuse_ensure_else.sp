# ensure with no else Name: the failure has no name to reject with, so it is refused with its line
type Account = record
    balance: int

action spend(acc: Account, amount: int)
    changes acc
    decrease acc.balance by amount
    ensure acc.balance >= 0

main
    let a = Account(5)
    try spend(a, 1)
    else
        io.print("x")
