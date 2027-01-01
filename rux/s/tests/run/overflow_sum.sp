# a result past the ends of int stops with its line
use io

main
    let top = 9223372036854775807
    let low = 0 - top - 1
    let xs = [9223372036854775807, 1]
    let m = sum x for x in xs
    io.print("past")
