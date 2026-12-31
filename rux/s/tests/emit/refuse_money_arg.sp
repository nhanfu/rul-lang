# an int argument for a money parameter is refused with its line (5 would be 5 cents)
use io

function charge(unit: money) -> money
    return unit

main
    let c = charge(5)
    io.print("{c}")
