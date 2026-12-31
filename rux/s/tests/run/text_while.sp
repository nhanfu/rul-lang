# text with no text value: a while loop prints text literals with int, call and text-literal parts
# (the strings module and text equality are refused, see refuse_text_*.sp and rux/s/README.md)
use io

function square(n: int) -> int
    return n * n

main
    let i = 1
    while i <= 3
        io.print("row {i}: square {square(i)} ({"ok"})")
        set i = i + 1
    io.print("done")
