# strings.slice returns a text (and stops on a bad range): a call of it in a { } part is refused with the line of the print (rux/s/README.md)
use io

main
    let n = 3
    io.print("{n} {strings.slice("abc", 0, 2)}")
