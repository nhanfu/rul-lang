# for each over a list of text
use io

main
    let parts = strings.split("a,b", ",")
    for each p in parts
        io.print(p)
