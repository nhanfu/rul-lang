# a for each over a list of text is not written: refused with its line
use io

main
    let parts = strings.split("a,b", ",")
    for each p in parts
        io.print(p)
