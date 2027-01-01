# a list literal as the result of a function, and as an argument inside a { } part
use io

function f() -> list of int
    return [1, 2]

function h(n: int) -> list of int max 3
    if n > 0
        return [n]
    return []

function g(x: list of int) -> int
    return count(x)

main
    for each r in f()
        io.print("{r}")
    io.print("{count(h(4))} {count(h(0))}")
    io.print("{g([1, 2])}")
    let t = "n={g([1, 2, 3])}"
    io.print(t)
