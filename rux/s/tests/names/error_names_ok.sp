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
        io.print("low")
    try get(1)
    else BadIndex
        io.print("bad")
