# a text value with an escape other than \" \\ \{ is refused with its line
use io

main
    let t = "a\qb"
    io.print(t)
