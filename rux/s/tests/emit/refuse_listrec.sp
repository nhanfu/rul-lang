use io

type Inner = record
    v: int

type Line = record
    qty: int
    inner: Inner

type Order = record
    lines: list of Line

main
    io.print("x")
