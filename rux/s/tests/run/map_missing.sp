# a read of a key that is not in the map stops the program with its line (exit 61): the print
# before it is written, the one after it is not
use io

main
    let m = map of int to int
    add 1 to m at 1
    io.print("before")
    io.print("{m[1]}")
    io.print("{m[2] + 1}")
    io.print("after")
