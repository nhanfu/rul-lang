# return in an action with no -> type is refused with its line
action f(x: int)
    reject Bad if x < 0
    return x

main
    f(3)
