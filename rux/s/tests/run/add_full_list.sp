# add to a list at its max in an action that changes a list returns Full: with no else in main the
# program stops, exit 62
use io

action fill(xs: list of int max 2)
    changes xs
    add 1 to xs
    add 2 to xs
    add 3 to xs

main
    let ys = list of int max 2
    try fill(ys)
    io.print("done")
