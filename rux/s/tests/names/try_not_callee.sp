action sell(stock: int, amount: int)
    reject SoldOut if stock < amount

main
    try sell(5, 3)
    else Missing
        io.print("x")
