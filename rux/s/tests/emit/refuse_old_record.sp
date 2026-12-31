# old of a record: the snapshot would copy the whole record, which is not written, so it is refused
type Account = record
    balance: int

action spend(acc: Account, amount: int)
    changes acc
    decrease acc.balance by amount
    ensure old acc == acc else Same

main
    let a = Account(5)
    try spend(a, 1)
    else Same
        io.print("x")
