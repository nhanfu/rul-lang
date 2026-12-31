# text equality: == and != compare the bytes of two texts, in an if, in and, and in a function
use io

function same(a: text, b: text) -> int
    if a == b
        return 1
    return 0

main
    let x = "abc"
    let y = "ab"
    let z = strings.slice("xabc", 1, 4)
    if x == z
        io.print("x = z")
    if x != y
        io.print("x != y")
    if "" == strings.slice(x, 2, 2)
        io.print("empty")
    if x == "abd"
        io.print("no")
    else
        io.print("abd differs")
    if x == z and y != x
        io.print("and holds")
    io.print("same {same(x, z)} {same(x, y)}")
