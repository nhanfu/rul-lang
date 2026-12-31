# a let try of a record with a list field: Rux takes no record field that holds a list as a value,
# so the copy is refused at the field
type Box = record
    xs: list of int
    n: int

action mk(x: int) -> Box
    reject Bad if x < 0
    return Box(list of int, x)

action use(x: int) -> int
    let b = try mk(x)
    else Bad
        return 0 - 1
    return b.n

main
    io.print("x")
