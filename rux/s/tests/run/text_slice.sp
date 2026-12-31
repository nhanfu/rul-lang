# strings.char_at and strings.slice return texts: a character is one byte, a slice is from ..< to;
# a range outside the text stops the program with its line (the last print)
use io

function middle(s: text) -> text
    return strings.slice(s, 1, strings.length(s) - 1)

main
    let t = "hello"
    let c = strings.char_at(t, 1)
    io.print("char {c}")
    io.print("slice {strings.slice(t, 1, 4)}")
    io.print("middle {middle(t)}")
    io.print("empty [{strings.slice(t, 2, 2)}]")
    io.print("last {strings.char_at(t, strings.length(t) - 1)}")
    let k = 9
    io.print("oops {strings.char_at(t, k)}")
    io.print("never")
