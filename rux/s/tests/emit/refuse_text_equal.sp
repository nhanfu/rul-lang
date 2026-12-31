# text equality compares two text values, and Rux has none: a condition that compares texts is refused with the line of the if (rux/s/README.md)
use io

main
    let n = 3
    if "abc" == "abc"
        io.print("same {n}")
