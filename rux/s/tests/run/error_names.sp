use io

# the errors of a callee pass through the action that calls it: a try in outer with no else gives Low to main
action inner(stock: int)
    reject Low if stock < 1

action outer(stock: int)
    try inner(stock)

function get(i: int) -> int raises BadIndex
    require i >= 0 else BadIndex
    return i

main
    try outer(5)
    else Low
        io.print("no")
    io.print("outer ok")
    try outer(0)
    else Low
        io.print("low passed through outer")
    try get(3)
    else BadIndex
        io.print("no")
    try get(0 - 1)
    else BadIndex
        io.print("bad index")
