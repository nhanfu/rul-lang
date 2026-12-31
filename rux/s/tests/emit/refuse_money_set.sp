# a money value set into an int place is refused with its line
use io

main
    let count = 1
    let price = 2.50
    set count = price
    io.print("{count}")
