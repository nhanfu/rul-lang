# else if: the branches are tried in order, and an else if condition is tested only after the ones before failed
use io

function sign(x: int) -> int
    if x < 0
        return 0 - 1
    else if x == 0
        return 0
    else
        return 1

function pick(k: int, s: int) -> int
    if k == 0
        return 100
    else if s > 10
        return s
    else if k < 0
        return 0 - 5
    else
        return k

main
    io.print("{sign(0 - 3)}")
    io.print("{sign(0)}")
    io.print("{sign(7)}")
    io.print("{pick(0, 50)}")
    io.print("{pick(3, 50)}")
    io.print("{pick(0 - 2, 4)}")
    io.print("{pick(3, 4)}")
