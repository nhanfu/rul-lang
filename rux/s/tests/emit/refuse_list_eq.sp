# a whole list takes no operator
use io
type R = record
    a: int
    b: int
type V = A(x: int) | B
main
    let a = [1]
    if a == a
        io.print("b")
