# a text argument for an int parameter is refused with the line of the call
use io

function f(x: int) -> int
    return x

main
    let t = io.read_all()
    let v = f(t)
    io.print("{v}")
