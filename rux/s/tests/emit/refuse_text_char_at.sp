# strings.char_at returns a text, and a text is not a Rux value: a call of it in a { } part is refused with the line of the print (rux/s/README.md)
use io

main
    let n = 3
    io.print("{n} {strings.char_at("abc", 1)}")
