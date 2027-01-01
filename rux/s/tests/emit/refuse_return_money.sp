# a plain int returned from an action whose result is money is refused: it would be read as cents
action f(x: int) -> money
    return 1

main
    io.print("x")
