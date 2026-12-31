action sell(stock: int, amount: int)
    reject SoldOut if stock < amount

main
    let total = try nosuch(5, 3)
    else SoldOut
        return 1
