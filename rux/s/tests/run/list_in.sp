# x in xs for a list of ints, texts, bools and tags
use io
use strings

type Color = Red | Green | Blue

function has(xs: list of int, x: int) -> bool
    return x in xs

main
    let xs = [3, 1, 4]
    if 1 in xs and not (2 in xs)
        io.print("int")
    io.print("{has(xs, 4)} {5 in xs} {1 + 3 in xs} {2 in [1, 2]}")
    let words = strings.split("a bb c", " ")
    if "bb" in words
        io.print("text")
    let n = 2
    io.print("{"b{n}" in words} {"c" in words}")
    let cs = [Red, Blue]
    io.print("{Blue in cs} {Green in cs}")
    let b = [true]
    io.print("{false in b}")
    let i = 0
    while i in xs or i < 2
        increase i by 1
    io.print("{i}")
