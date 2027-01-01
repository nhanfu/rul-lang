# a division by zero stops with its line
use io

function part(a: int, b: int) -> int
    return a / b

main
    io.print("{part(7, 2)}")
    io.print("{part(7, 0)}")
