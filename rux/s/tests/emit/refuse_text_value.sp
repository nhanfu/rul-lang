# a text value with a { } part is not written (the parts are joined at run time, not yet): the let is refused
use io

main
    let n = 3
    let word = "a{n}"
    io.print("{n} {word}")
