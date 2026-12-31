# the strings module is not written: a call of it in a { } part is refused with the line of the print
use io

main
    let n = 3
    io.print("{n} {strings.length("abc")}")
