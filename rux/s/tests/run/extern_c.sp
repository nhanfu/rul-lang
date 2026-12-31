use io

# a C library function: the call is direct, and the result is an int (no ensure: nothing outside is proved)
extern function labs(x: int) -> int
    from c "libc.so.6"

extern function getpid() -> int
    from c "libc.so.6"

function distance(a: int, b: int) -> int
    return labs(a - b)

main
    let a = labs(0 - 7)
    io.print("labs {a}")
    io.print("distance {distance(3, 10)}")
    if getpid() > 0
        io.print("pid ok")
