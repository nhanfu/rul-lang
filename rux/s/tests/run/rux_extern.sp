use io

extern function weigh(a: int, t: text) -> int
    from rux "meter.weigh"

main
    let x = weigh(2, "ab")
    io.print("{x}")
    io.print("{weigh(0, "")}")
