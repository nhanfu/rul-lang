# a function with an int result cannot return a text value: refused with the line of the return
use io

function f() -> int
    let t = "a"
    return t

main
    io.print("{f()}")
