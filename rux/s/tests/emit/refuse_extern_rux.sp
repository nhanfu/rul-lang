use io

extern function labs(x: int) -> int
    from rux "util.labs"

main
    io.print("{labs(0 - 7)}")
