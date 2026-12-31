# add to a list at its max in an action that changes a list is refused with its line: the Full return
# would carry the list in the Out_ struct, and Rux takes no list as a field value
action fill(xs: list of int max 2)
    changes xs
    add 1 to xs
    add 2 to xs
    add 3 to xs

main
    let ys = list of int max 2
    try fill(ys)
    io.print("done")
