function f(x: int) -> int
    let y = x
    while y > 0
        set y = y - 1
    return y

main
    io.print("{f(3)}")
