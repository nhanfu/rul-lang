# text: literals, the escapes \" \\ \{, a bare } and #, {expr} parts (int, money, a call), a text
# literal inside { } written in place (its own escapes and parts), and an empty text
use io

function twice(n: int) -> int
    return n * 2

main
    let n = 3
    let price = 2.50
    io.print("plain text")
    io.print("quote \"q\" back \\ open \{n} close } hash # end")
    io.print("")
    io.print("int {n} twice {twice(n)} money {price} {0.05}")
    io.print("in text {"x {n} \"y\" } z"} after")
    io.print("nested {"p {n + 1} {"q"}"}")
    io.print("back \\ then {n} and }")
