# a text value with a { } part is not written: its let is refused with its line
use io

main
    let n = 3
    let word = "a{n}"
    io.print("{word}")
