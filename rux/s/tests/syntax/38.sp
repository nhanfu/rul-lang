action sell(stock: int, amount: int) -> money
    changes stock
    reject SoldOut if stock < amount
    return amount

main
    let total = try sell(5, 3)
    else SoldOut
        return 1
