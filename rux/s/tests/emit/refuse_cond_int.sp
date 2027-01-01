# only a bool is a condition
use io

type R = record
    a: int

main
    let x = R(1)
    if x.a
        io.print("yes")
