# add to a list at its max inside an action: Full is raised to the caller's try (else Full), the
# writes of the action are not kept, and an action with no else passes Full on to its caller
use io

action pack(n: int, total: int)
    let bag = list of int max 2
    add 1 to bag
    add 2 to bag
    add n to bag
    add 9 to bag

action outer(n: int)
    try pack(n, 0)

main
    try pack(5, 0)
    else Full
        io.print("pack full")
    try outer(5)
    else Full
        io.print("outer full")
    io.print("done")
