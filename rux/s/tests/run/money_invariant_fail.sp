# a money value below the invariant stops the program with the line of the invariant
use io

type Line = record
    price: money
    invariant price >= 0.00

main
    let ok = Line(1.00)
    io.print("first {ok.price}")
    let bad = Line(0.00 - 1.00)
    io.print("never {bad.price}")
