# strings.join of a list from strings.split: the separator is a text value or a text literal with a
# part, and the joined text is a let, a print or a part of a print
use io

main
    let parts = strings.split("a,b,,c", ",")
    io.print(strings.join(parts, "-"))
    io.print("[{strings.join(parts, "")}]")
    let sep = " + "
    let s = strings.join(strings.split("x y z", " "), sep)
    io.print(s)
    let one = strings.join(strings.split("solo", ","), "|")
    io.print("{one} {strings.length(one)}")
    let n = 2
    io.print(strings.join(strings.split("p-q", "-"), "{n}"))
