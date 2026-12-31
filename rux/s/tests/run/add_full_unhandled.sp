# a Full with no else in main: no caller can take it, so the program stops with the unhandled error
use io

action pack(n: int)
    let bag = list of int max 1
    add n to bag
    add n to bag
    io.print("not reached")

main
    try pack(3)
    io.print("not reached either")
