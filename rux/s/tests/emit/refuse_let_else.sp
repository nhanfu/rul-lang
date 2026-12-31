# a let try whose else block does not end with return or stop is refused with its line
action f(x: int) -> int
    reject Bad if x < 0
    return x

action g(x: int) -> int
    let v = try f(x)
    else Bad
        io.print("bad")
    return v

main
    io.print("x")
