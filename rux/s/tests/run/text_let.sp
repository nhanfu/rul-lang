# a text literal with { } parts is a value: let, print, and parts that are an int, a money, a text
# (a call, a literal in braces) and an escape; the parts are computed before the text is built
use io

function price() -> money
    return 2.50

main
    let n = 3
    let word = "a{n}"
    io.print("{word}")
    let p = 1.05
    let line = "[{word}|{p}|{price()}]"
    io.print(line)
    let t = "x\"y\{z}"
    io.print(t)
    let nested = "<{"in{n}"}>"
    io.print(nested)
    let neg = "{0 - n}"
    io.print(neg)
