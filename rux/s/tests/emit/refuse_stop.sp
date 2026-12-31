# stop outside a loop is refused with its line
function f(x: int) -> int
    let y = x
    stop
    return y

main
    io.print("{f(3)}")
