# a list of text is not a parameter: refused with the line of the function
use io

function f(xs: list of text) -> int
    return 1

main
    io.print("x")
