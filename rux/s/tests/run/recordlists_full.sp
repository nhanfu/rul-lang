# a list of records with a max: the item past the max stops the program with Full, exit 60
use io

type Line = record
    qty: int

main
    let xs = list of Line max 2
    add Line(1) to xs
    add Line(2) to xs
    add Line(3) to xs
    io.print("not reached")
