# a text value is not a Rux value (no strings): a let of a text is refused with its line
use io

main
    let n = 3
    let word = "abc"
    io.print("{n} {word}")
