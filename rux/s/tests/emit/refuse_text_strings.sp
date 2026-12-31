# int(t) is optional (its value is read only by a let with else): in a { } part it is refused with the line of the print
use io

main
    let n = 3
    io.print("{n} {int("abc")}")
