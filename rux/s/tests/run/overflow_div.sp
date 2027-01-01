# a result past the ends of int stops with its line
use io

main
    let top = 9223372036854775807
    let low = 0 - top - 1
    let m = low / (0 - 1)
    io.print("past")
