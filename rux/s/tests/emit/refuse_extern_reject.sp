use io

extern function labs(x: int) -> int
    from c "libc.so.6"
    reject Unavailable

main
    io.print("{labs(0 - 7)}")
