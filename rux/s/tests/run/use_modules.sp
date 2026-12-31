# `use io` and `use strings` are accepted (the module calls are written where they are used):
# a program with both lines prints a joined text and a length, and exits 0
use io
use strings

main
    let parts = strings.split("the cat the", " ")
    io.print(strings.join(parts, "_"))
    let n = strings.length("abc")
    io.print("{n}")
