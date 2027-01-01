# for each ... in parallel runs its passes in order (a note says so)
use io

main
    let n = 0
    for each x in [1, 2, 3] in parallel
        increase n by x
    for each x in [4, 5] where x > 4 in parallel
        increase n by x
    io.print("{n}")
