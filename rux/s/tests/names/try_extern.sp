extern function labs(x: int) -> int
    from c "libc.so.6"

action sell(stock: int)
    reject SoldOut if stock < 1

main
    try sell(5)
    else SoldOut
        io.print("x")
