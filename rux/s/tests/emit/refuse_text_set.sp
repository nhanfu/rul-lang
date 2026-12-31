# a text value is not an int: set of an int place from a text is refused with its line
use io

main
    let n = 0
    let t = io.read_all()
    set n = t
    io.print("{n}")
