# money times money has no unit, so the line is refused (money times an int is written)
use io

main
    let price = 2.50
    let twice = price * price
    io.print("{twice}")
