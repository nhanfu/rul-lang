# a let try of a record with a list field: the lists are copied after the binding
type Box = record
    xs: list of int
    n: int

action mk(x: int) -> Box
    reject Bad if x < 0
    return Box(list of int, x)

action use(x: int) -> int
    # x is the value of the record built in mk
    let b = try mk(x)
    else Bad
        return 0 - 1
    return b.n

main
    let r = try use(3)
    else Bad
        return 1
    io.print("{r}")
