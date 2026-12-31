use io

# reject is only written in an action: in a function it is refused with its line
function f(x: int) -> int
    reject Bad if x < 0
    return x

main
    io.print("{f(3)}")
