# ensure inside an if: only the top level of an action is tested at its returns, so it is refused
type Account = record
    balance: int

action spend(acc: Account, amount: int)
    changes acc
    decrease acc.balance by amount
    if amount > 1
        ensure acc.balance >= 0 else Short

main
    let a = Account(5)
    try spend(a, 1)
    else Short
        io.print("x")
