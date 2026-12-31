# let NAME = try of an action with no -> type is refused with its line: it has no value
action f(x: int)
    reject Bad if x < 0

action g(x: int) -> int
    let v = try f(x)
    return v

main
    io.print("x")
