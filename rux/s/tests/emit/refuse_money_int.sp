# a plain int next to money is refused: 5 would be read as 5 cents (write 0.05 for five cents)
use io

main
    let price = 2.50
    let more = price + 5
    io.print("{more}")
